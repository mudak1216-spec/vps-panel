// ns-dns-demux (panel v80) - satu front-end UDP untuk delegasi SlowDNS.
//
// Akar masalah v79 (19 Des 2026, ns-xmc7): chain SLOWDNS_MERGED punya
// TIGA tujuan DNAT berbeda (apex -> 127.0.0.1:5354, nsinject- ->
// 127.0.0.1:15354, umum -> 127.0.0.1:5300) dipilih string-match.
// Tabel nat netfilter hanya dievaluasi untuk paket PERTAMA sebuah
// flow conntrack (tuple resolverIP:port -> VPS:53); paket berikutnya
// dari tuple yang sama memakai mapping DNAT flow itu TANPA evaluasi
// ulang. Resolver operator/Cloudflare/AdGuard memakai ulang tuple
// sumber yang sama untuk banyak query, jadi query pertama (apex atau
// nsinject-) mem-pin seluruh flow ke backend yang salah: poll
// SlowDNS standar nyasar ke relay apex python (timeout 4 dtk, satu
// respons) atau dibuang NSDNS -> handshake timeout / SERVFAIL.
// Google egress tuple-nya bervariasi sehingga poll langsung ke
// backend benar dan terlihat sehat. CT --zone (v73) pernah dicoba
// dan dicabut (v75) karena merusak jalur balasan.
//
// Perbaikan v80: SATU tujuan DNAT saja (127.0.0.1:5353 demux ini),
// sehingga pinning conntrack tidak berbahaya. Demux me-routing
// SETIAP paket berdasarkan QNAME:
//   - QNAME persis apex delegasi -> jawab NOERROR authoritative
//     inline (NS/SOA asli, qtype lain NODATA), case-insensitive.
//   - QNAME di bawah NS NSDNS terkonfigurasi -> NSDNS :15354 saat
//     engine legacy (default), atau slowdns-dark :5302 saat engine
//     dark1f (Dark VPN Only, app-lock dark). Engine dibaca dari
//     /etc/slowdns/engine tiap cache 2 dtk; file hilang/tidak valid
//     = legacy (fail-closed, tidak pernah menebak dark1f).
//   - QNAME di bawah NS 1FTunnel/Xray -> slowdns-1ft :5301
//     (binary khusus 1FTunnel, app-lock aktif).
//   - QNAME di bawah NS HC -> dnstt merged :5300 -> relay HC.
//
// NS WAJIB TERPISAH per mesin/aplikasi: query DNS 1FTunnel (app-lock
// KK) dan mesin lain (NK/SVCB) bentuknya sama persis, server tidak
// bisa membedakan siapa yang datang sebelum handshake. Satu-satunya
// pembeda sebelum handshake adalah suffix NS di QNAME. Karena itu
// routing di sini per suffix NS terkonfigurasi (match terpanjang),
// BUKAN menebak dari isi query. Bila satu nama NS terdaftar untuk
// dua peran sekaligus, query di bawahnya ambigu -> dibuang (tidak
// ditebak ke salah satu mesin). Fallback label nsinject- hanya untuk
// nama lama yang belum ada di file domain.
//
// Relay per query memakai socket upstream sendiri (backend melihat
// 127.0.0.1:ephemeral; identitas klien dnstt/NSDNS ada di payload
// clientID, bukan IP sumber), deadline panjang untuk long-poll,
// respons pertama langsung direlai, respons tambahan dalam jendela
// idle singkat ikut direlai. Konkuren ratusan qps: goroutine per
// paket + batas pending.
//
// Env override pengujian: NS_DEMUX_PORT, NS_DEMUX_BIND (koma),
// NS_DEMUX_SLOWDNS_PORT, NS_DEMUX_NSDNS_PORT, NS_DEMUX_DARK_PORT,
// NS_DEMUX_ENGINE (legacy|dark1f), NS_DEMUX_ENGINE_FILE,
// NS_DEMUX_DOMAIN_FILES (koma), NS_DEMUX_HOST_FILE,
// NS_DEMUX_TIMEOUT_SEC, NS_DEMUX_1FTUNNEL_PORT, NS_DEMUX_IDLE_MS,
// NS_DEMUX_MAX_PENDING.
// Tidak membaca kredensial/secret apa pun.
package main

import (
	"encoding/binary"
	"fmt"
	"net"
	"os"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

const version = "ns-dns-demux v85 (engine legacy NSDNS :15354 / dark1f Dark VPN Only :5302)"

var (
	port        = envInt("NS_DEMUX_PORT", 5353)
	slowdnsPort = envInt("NS_DEMUX_SLOWDNS_PORT", 5300)
	oneFtPort   = envInt("NS_DEMUX_1FTUNNEL_PORT", 5301)
	nsdnsPort   = envInt("NS_DEMUX_NSDNS_PORT", 15354)
	darkPort    = envInt("NS_DEMUX_DARK_PORT", 5302)
	engineFile  = envStr("NS_DEMUX_ENGINE_FILE", "/etc/slowdns/engine")
	timeoutSec  = envInt("NS_DEMUX_TIMEOUT_SEC", 60)
	idleMs      = envInt("NS_DEMUX_IDLE_MS", 250)
	maxPending  = envInt("NS_DEMUX_MAX_PENDING", 16384)
	domainFiles = splitEnv("NS_DEMUX_DOMAIN_FILES",
		"/etc/slowdns/nsdomain,/etc/slowdns/hc-domain,"+
			"/etc/slowdns/xray-domain,/etc/nsdns/nsdomain")
	hostFile = envStr("NS_DEMUX_HOST_FILE", "/etc/xray/domain")
)

const ttl = 60

var (
	statApex    atomic.Uint64
	statAmbig   atomic.Uint64
	statSlow    atomic.Uint64
	statOneFt   atomic.Uint64
	statNSDNS   atomic.Uint64
	statDark    atomic.Uint64
	statDrop    atomic.Uint64
	statTimeout atomic.Uint64
	pending     atomic.Int64
)

func envStr(k, d string) string {
	if v := strings.TrimSpace(os.Getenv(k)); v != "" {
		return v
	}
	return d
}
func envInt(k string, d int) int {
	if v := strings.TrimSpace(os.Getenv(k)); v != "" {
		if n, err := strconv.Atoi(v); err == nil {
			return n
		}
	}
	return d
}
func splitEnv(k, d string) []string {
	var out []string
	for _, p := range strings.Split(envStr(k, d), ",") {
		if p = strings.TrimSpace(p); p != "" {
			out = append(out, p)
		}
	}
	return out
}

// --- domain apex (cache 2 dtk) -------------------------------------------
type apexRoute struct {
	name    string
	role    string // 1ftunnel|hc|xray|nsdns
	backend int
}

var (
	apexMu      sync.Mutex
	apexCache   []apexRoute
	apexLoaded  time.Time
	hostCache   string
	engineCache string
)

func readNameFile(path string) string {
	b, err := os.ReadFile(path)
	if err != nil {
		return ""
	}
	for _, line := range strings.Split(string(b), "\n") {
		if name := strings.ToLower(strings.TrimSuffix(strings.TrimSpace(line), ".")); name != "" {
			return name
		}
	}
	return ""
}

// currentEngineLocked: hanya nilai persis "dark1f" yang mengaktifkan
// Dark VPN Only; kosong/hilang/tidak valid = legacy (fail-closed).
// Override env NS_DEMUX_ENGINE hanya untuk pengujian.
func currentEngineLocked() string {
	if v := strings.ToLower(strings.TrimSpace(os.Getenv("NS_DEMUX_ENGINE"))); v != "" {
		if v == "dark1f" {
			return "dark1f"
		}
		return "legacy"
	}
	if readNameFile(engineFile) == "dark1f" {
		return "dark1f"
	}
	return "legacy"
}

func roleOfFile(path, engine string) (string, int) {
	switch {
	case strings.Contains(path, "nsdns"):
		if engine == "dark1f" {
			return "dark", darkPort
		}
		return "nsdns", nsdnsPort
	case strings.Contains(path, "hc-domain"):
		return "hc", slowdnsPort
	case strings.Contains(path, "xray-domain"):
		return "xray", oneFtPort
	default:
		return "1ftunnel", oneFtPort
	}
}

func apexDomains() ([]apexRoute, string, string) {
	apexMu.Lock()
	defer apexMu.Unlock()
	if time.Since(apexLoaded) < 2*time.Second && apexCache != nil {
		return apexCache, hostCache, engineCache
	}
	engine := currentEngineLocked()
	var out []apexRoute
	for _, f := range domainFiles {
		name := readNameFile(f)
		if name == "" {
			continue
		}
		role, backend := roleOfFile(f, engine)
		// Nama sama untuk dua peran SENGAJA dipertahankan dua-duanya:
		// route() mendeteksinya sebagai ambigu, bukan memilih diam-diam.
		out = append(out, apexRoute{name: name, role: role, backend: backend})
	}
	apexCache, hostCache, engineCache, apexLoaded = out, readNameFile(hostFile), engine, time.Now()
	return apexCache, hostCache, engineCache
}

func validHostname(name string) bool {
	if name == "" || len(name) > 253 || strings.Contains(name, "_") {
		return false
	}
	for _, label := range strings.Split(name, ".") {
		if label == "" || len(label) > 63 {
			return false
		}
		for _, c := range label {
			if !(c >= 'a' && c <= 'z' || c >= '0' && c <= '9' || c == '-') {
				return false
			}
		}
	}
	return true
}

// --- parsing DNS ----------------------------------------------------------
type question struct {
	labels []string
	qtype  uint16
	qend   int
	edns   bool
}

func parseQuestion(msg []byte) *question {
	if len(msg) < 12 {
		return nil
	}
	flags := binary.BigEndian.Uint16(msg[2:4])
	qd := binary.BigEndian.Uint16(msg[4:6])
	if flags&0x8000 != 0 || flags&0x7800 != 0 || qd != 1 {
		return nil
	}
	var labels []string
	off := 12
	for {
		if off >= len(msg) {
			return nil
		}
		n := int(msg[off])
		if n == 0 {
			off++
			break
		}
		if n&0xC0 != 0 || off+1+n > len(msg) {
			return nil
		}
		labels = append(labels, string(msg[off+1:off+1+n]))
		off += 1 + n
	}
	if off+4 > len(msg) {
		return nil
	}
	q := &question{labels: labels,
		qtype: binary.BigEndian.Uint16(msg[off : off+2]), qend: off + 4}
	an := int(binary.BigEndian.Uint16(msg[6:8]))
	ns := int(binary.BigEndian.Uint16(msg[8:10]))
	ar := int(binary.BigEndian.Uint16(msg[10:12]))
	pos := q.qend
	for i := 0; i < an+ns+ar; i++ {
		for {
			if pos >= len(msg) {
				return q
			}
			n := int(msg[pos])
			if n == 0 {
				pos++
				break
			}
			if n&0xC0 == 0xC0 {
				pos += 2
				break
			}
			pos += 1 + n
		}
		if pos+10 > len(msg) {
			return q
		}
		typ := binary.BigEndian.Uint16(msg[pos : pos+2])
		rdlen := int(binary.BigEndian.Uint16(msg[pos+8 : pos+10]))
		if i >= an+ns && typ == 41 {
			q.edns = true
		}
		pos += 10 + rdlen
		if pos > len(msg) {
			return q
		}
	}
	return q
}

func encodeName(name string) []byte {
	var out []byte
	for _, label := range strings.Split(strings.TrimSuffix(name, "."), ".") {
		if len(label) > 63 {
			label = label[:63]
		}
		if label != "" {
			out = append(out, byte(len(label)))
			out = append(out, label...)
		}
	}
	return append(out, 0)
}

func rr(typ uint16, rdata []byte) []byte {
	out := []byte{0xC0, 0x0C}
	var tmp [10]byte
	binary.BigEndian.PutUint16(tmp[0:2], typ)
	binary.BigEndian.PutUint16(tmp[2:4], 1)
	binary.BigEndian.PutUint32(tmp[4:8], ttl)
	binary.BigEndian.PutUint16(tmp[8:10], uint16(len(rdata)))
	out = append(out, tmp[:]...)
	return append(out, rdata...)
}

func soaRdata(apex, host string) []byte {
	out := encodeName(host)
	out = append(out, encodeName("hostmaster."+apex)...)
	var tmp [20]byte
	binary.BigEndian.PutUint32(tmp[0:4], 1)
	binary.BigEndian.PutUint32(tmp[4:8], 3600)
	binary.BigEndian.PutUint32(tmp[8:12], 600)
	binary.BigEndian.PutUint32(tmp[12:16], 86400)
	binary.BigEndian.PutUint32(tmp[16:20], ttl)
	return append(out, tmp[:]...)
}

func buildApexResponse(msg []byte, q *question, apex, host string) []byte {
	if !validHostname(host) {
		host = apex
	}
	var answers, authority []byte
	an, ns := 0, 0
	switch q.qtype {
	case 2: // NS
		answers, an = rr(2, encodeName(host)), 1
	case 6: // SOA
		answers, an = rr(6, soaRdata(apex, host)), 1
	default: // NODATA
		authority, ns = rr(6, soaRdata(apex, host)), 1
	}
	qid := binary.BigEndian.Uint16(msg[0:2])
	flags := binary.BigEndian.Uint16(msg[2:4])
	ar := 0
	if q.edns {
		ar = 1
	}
	resp := make([]byte, 12, 12+q.qend-12+len(answers)+len(authority)+11)
	binary.BigEndian.PutUint16(resp[0:2], qid)
	binary.BigEndian.PutUint16(resp[2:4], 0x8400|(flags&0x0100))
	binary.BigEndian.PutUint16(resp[4:6], 1)
	binary.BigEndian.PutUint16(resp[6:8], uint16(an))
	binary.BigEndian.PutUint16(resp[8:10], uint16(ns))
	binary.BigEndian.PutUint16(resp[10:12], uint16(ar))
	resp = append(resp, msg[12:q.qend]...)
	resp = append(resp, answers...)
	resp = append(resp, authority...)
	if q.edns {
		resp = append(resp, 0)
		var tmp [10]byte
		binary.BigEndian.PutUint16(tmp[0:2], 41)
		binary.BigEndian.PutUint16(tmp[2:4], 4096)
		resp = append(resp, tmp[:]...)
	}
	return resp
}

// backendPort: 0 = jawab apex inline, -1 = ambigu (buang).
func route(q *question) (backend int, apex string) {
	qname := strings.ToLower(strings.Join(q.labels, "."))
	apexes, _, engine := apexDomains()
	for _, a := range apexes {
		if qname == a.name {
			return 0, a.name
		}
	}
	// Match suffix NS terpanjang: inilah pembeda mesin sebelum
	// handshake. Dua peran dengan nama NS sama = ambigu.
	best := -1
	ambig := false
	for _, a := range apexes {
		if !strings.HasSuffix(qname, "."+a.name) {
			continue
		}
		if len(a.name) > best {
			best, backend, ambig = len(a.name), a.backend, false
		} else if len(a.name) == best && a.backend != backend {
			ambig = true
		} else if len(a.name) == best {
			// Backend sama tapi peran beda (mis. 1FTunnel vs HC di
			// :5300): server merged tetap tidak bisa membedakan
			// handshake-nya, jadi sama-sama ambigu.
			ambig = true
		}
	}
	if best >= 0 {
		if ambig {
			return -1, ""
		}
		return backend, ""
	}
	// Nama belum terkonfigurasi: fallback label nsinject- mengikuti
	// engine (legacy NSDNS :15354, dark1f Dark VPN Only :5302).
	for _, label := range q.labels {
		if strings.HasPrefix(strings.ToLower(label), "nsinject-") {
			if engine == "dark1f" {
				return darkPort, ""
			}
			return nsdnsPort, ""
		}
	}
	return slowdnsPort, ""
}

func handle(reply func([]byte), msg []byte) {
	q := parseQuestion(msg)
	backend := slowdnsPort // malformed: teruskan, backend yang membuang
	var apex string
	if q != nil {
		backend, apex = route(q)
	}
	if backend < 0 {
		statAmbig.Add(1)
		return // NS sama untuk dua mesin: tidak ditebak
	}
	if backend == 0 {
		_, host, _ := apexDomains()
		statApex.Add(1)
		reply(buildApexResponse(msg, q, apex, host))
		return
	}
	if backend == darkPort {
		statDark.Add(1)
	} else if backend == nsdnsPort {
		statNSDNS.Add(1)
	} else if backend == oneFtPort {
		statOneFt.Add(1)
	} else {
		statSlow.Add(1)
	}
	if pending.Add(1) > int64(maxPending) {
		pending.Add(-1)
		statDrop.Add(1)
		return
	}
	defer pending.Add(-1)

	up, err := net.DialUDP("udp", nil,
		&net.UDPAddr{IP: net.IPv4(127, 0, 0, 1), Port: backend})
	if err != nil {
		statDrop.Add(1)
		return
	}
	defer up.Close()
	// Buffer besar: respons TXT downstream bisa ~1-4KB, burst poll.
	up.SetReadBuffer(1 << 20)
	if _, err := up.Write(msg); err != nil {
		statDrop.Add(1)
		return
	}
	qid := binary.BigEndian.Uint16(msg[0:2])
	deadline := time.Now().Add(time.Duration(timeoutSec) * time.Second)
	buf := make([]byte, 65535)
	got := false
	for {
		wait := time.Until(deadline)
		if got {
			// Respons tambahan (frame downstream berikutnya) hanya
			// dalam jendela idle singkat sesudah respons terakhir.
			if idle := time.Duration(idleMs) * time.Millisecond; idle < wait {
				wait = idle
			}
		}
		if wait <= 0 {
			break
		}
		up.SetReadDeadline(time.Now().Add(wait))
		n, err := up.Read(buf)
		if err != nil {
			break
		}
		if n < 12 || binary.BigEndian.Uint16(buf[0:2]) != qid ||
			binary.BigEndian.Uint16(buf[2:4])&0x8000 == 0 {
			continue // bukan balasan query ini
		}
		got = true
		resp := make([]byte, n)
		copy(resp, buf[:n])
		reply(resp)
	}
	if !got {
		statTimeout.Add(1)
	}
}

func serve(bind string) {
	ip := net.ParseIP(bind)
	if ip == nil {
		fmt.Printf("ns-dns-demux: bind tidak valid %s\n", bind)
		return
	}
	srv, err := net.ListenUDP("udp", &net.UDPAddr{IP: ip, Port: port})
	if err != nil {
		fmt.Printf("ns-dns-demux: bind %s:%d gagal: %v\n", bind, port, err)
		return
	}
	srv.SetReadBuffer(4 << 20)
	srv.SetWriteBuffer(4 << 20)
	apexes, _, engine := apexDomains()
	var routes []string
	for _, a := range apexes {
		routes = append(routes, a.role+"="+a.name)
	}
	fmt.Printf("ns-dns-demux listening on %s:%d engine=%s routes=%s slowdns=127.0.0.1:%d 1ftunnel=127.0.0.1:%d nsdns=127.0.0.1:%d dark=127.0.0.1:%d\n",
		bind, port, engine, strings.Join(routes, ","), slowdnsPort, oneFtPort, nsdnsPort, darkPort)
	buf := make([]byte, 65535)
	for {
		n, addr, err := srv.ReadFromUDP(buf)
		if err != nil {
			continue
		}
		msg := make([]byte, n)
		copy(msg, buf[:n])
		go handle(func(b []byte) { srv.WriteToUDP(b, addr) }, msg)
	}
}

func main() {
	if len(os.Args) > 1 && (os.Args[1] == "-version" || os.Args[1] == "--version") {
		fmt.Println(version)
		return
	}
	binds := splitEnv("NS_DEMUX_BIND", "127.0.0.1,::1")
	var wg sync.WaitGroup
	for _, b := range binds {
		wg.Add(1)
		go func(bind string) { defer wg.Done(); serve(bind) }(b)
	}
	go func() {
		t := time.NewTicker(300 * time.Second)
		for range t.C {
			if statApex.Load()+statSlow.Load()+statNSDNS.Load()+statDark.Load() > 0 {
				fmt.Printf("ns-dns-demux stats apex=%d slowdns=%d 1ftunnel=%d nsdns=%d dark=%d ambigu=%d drop=%d timeout=%d pending=%d\n",
					statApex.Load(), statSlow.Load(), statOneFt.Load(), statNSDNS.Load(), statDark.Load(), statAmbig.Load(),
					statDrop.Load(), statTimeout.Load(), pending.Load())
			}
		}
	}()
	wg.Wait()
}
