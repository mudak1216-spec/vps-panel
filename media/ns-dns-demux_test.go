package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func writeTestFile(t *testing.T, dir, name, content string) string {
	t.Helper()
	path := filepath.Join(dir, name)
	if err := os.WriteFile(path, []byte(content+"\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	return path
}

func resetDemuxCache() {
	apexMu.Lock()
	apexCache = nil
	apexLoaded = time.Time{}
	hostCache = ""
	engineCache = ""
	apexMu.Unlock()
}

func routeName(name string) int {
	backend, _ := route(&question{labels: strings.Split(name, ".")})
	return backend
}

// Engine legacy (default/fail-closed): nsinject -> NSDNS :15354,
// HC -> :5300, 1FTunnel/Xray -> :5301. Engine dark1f: hanya suffix
// nsinject/NSDNS yang pindah ke Dark VPN Only :5302.
func TestRouteEngineLegacyDark1f(t *testing.T) {
	dir := t.TempDir()
	nsdnsDir := filepath.Join(dir, "nsdns")
	if err := os.MkdirAll(nsdnsDir, 0o755); err != nil {
		t.Fatal(err)
	}
	oldFiles, oldEngineFile := domainFiles, engineFile
	oldEnv, hadEnv := os.LookupEnv("NS_DEMUX_ENGINE")
	defer func() {
		domainFiles, engineFile = oldFiles, oldEngineFile
		if hadEnv {
			os.Setenv("NS_DEMUX_ENGINE", oldEnv)
		} else {
			os.Unsetenv("NS_DEMUX_ENGINE")
		}
		resetDemuxCache()
	}()
	os.Unsetenv("NS_DEMUX_ENGINE")
	domainFiles = []string{
		writeTestFile(t, dir, "nsdomain", "ns-ab.example.com"),
		writeTestFile(t, dir, "hc-domain", "slow-ab.example.com"),
		writeTestFile(t, dir, "xray-domain", "nsx-ab.example.com"),
		writeTestFile(t, nsdnsDir, "nsdomain", "nsinject-ab.example.com"),
	}
	engineFile = filepath.Join(dir, "engine")

	cases := []struct {
		engine   string // isi file engine; "" = file tidak ada
		nsinject int
	}{
		{"", nsdnsPort},       // hilang = legacy (fail-closed)
		{"legacy", nsdnsPort}, // rollback NSDNS
		{"ngawur", nsdnsPort}, // tidak valid = legacy
		{"dark1f", darkPort},  // Dark VPN Only
		{"legacy", nsdnsPort}, // rollback lagi
	}
	for _, c := range cases {
		if c.engine == "" {
			os.Remove(engineFile)
		} else if err := os.WriteFile(engineFile, []byte(c.engine+"\n"), 0o644); err != nil {
			t.Fatal(err)
		}
		resetDemuxCache()
		if got := routeName("poll.nsinject-ab.example.com"); got != c.nsinject {
			t.Errorf("engine=%q nsinject route=%d, mau %d", c.engine, got, c.nsinject)
		}
		if got := routeName("poll.slow-ab.example.com"); got != slowdnsPort {
			t.Errorf("engine=%q HC route=%d, mau %d", c.engine, got, slowdnsPort)
		}
		if got := routeName("poll.ns-ab.example.com"); got != oneFtPort {
			t.Errorf("engine=%q 1FT route=%d, mau %d", c.engine, got, oneFtPort)
		}
		if got := routeName("poll.nsx-ab.example.com"); got != oneFtPort {
			t.Errorf("engine=%q Xray route=%d, mau %d", c.engine, got, oneFtPort)
		}
		// Fallback label nsinject- (nama belum terkonfigurasi)
		// mengikuti engine yang sama.
		if got := routeName("poll.nsinject-zz.example.org"); got != c.nsinject {
			t.Errorf("engine=%q fallback nsinject route=%d, mau %d", c.engine, got, c.nsinject)
		}
		// Apex delegasi tetap dijawab inline (0) di kedua engine.
		if got := routeName("nsinject-ab.example.com"); got != 0 {
			t.Errorf("engine=%q apex route=%d, mau 0", c.engine, got)
		}
	}
}
