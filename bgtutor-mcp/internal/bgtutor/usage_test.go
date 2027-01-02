package bgtutor

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"
)

func TestUsageAcrossDevices(t *testing.T) {
	store := UsageStore{Path: filepath.Join(t.TempDir(), "usage.json")}
	now := time.Now().UTC()
	var writers sync.WaitGroup
	for i := range 10 {
		writers.Go(func() {
			days := UsageDays{}
			for offset := range 35 {
				day := now.AddDate(0, 0, -offset).Format(time.DateOnly)
				days[day] = UsageDay{0.25, 100, i == 0}
			}
			if _, err := store.Merge(UsageSnapshot{fmt.Sprintf("%032x", i), days}, now); err != nil {
				t.Error(err)
			}
		})
	}
	writers.Wait()
	info, err := os.Stat(store.Path)
	if err != nil || info.Mode().Perm() != 0600 {
		t.Fatal("private ledger expected")
	}
	totals, err := store.Merge(UsageSnapshot{strings.Repeat("a", 32), UsageDays{}}, now)
	if err != nil || len(totals) != 35 || totals[now.Format(time.DateOnly)] != (UsageDay{2.50, 1000, true}) {
		t.Fatalf("totals %v %v", totals, err)
	}
	later := now.AddDate(0, 0, 50)
	more := UsageDays{}
	for i := range 35 {
		more[later.AddDate(0, 0, -i).Format(time.DateOnly)] = UsageDay{1, 1, false}
	}
	totals, err = store.Merge(UsageSnapshot{strings.Repeat("0", 32), more}, later)
	if err != nil || len(totals) != 0 {
		t.Fatal("old usage should expire when an offline device returns", err)
	}
}
