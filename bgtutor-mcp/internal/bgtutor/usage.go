package bgtutor

import (
	"fmt"
	"regexp"
	"sync"
	"time"
)

// UsageDay contains only cumulative estimates from one installation.
type UsageDay struct {
	USD     float64 `json:"usd"`
	Tokens  int64   `json:"tokens"`
	Partial bool    `json:"partial"`
}

type UsageDays map[string]UsageDay

type UsageSnapshot struct {
	Device string    `json:"device"`
	Days   UsageDays `json:"days"`
}

var installationID = regexp.MustCompile("^[0-9a-f]{32}$")

func (s UsageSnapshot) Valid() bool {
	if !installationID.MatchString(s.Device) || s.Days == nil || len(s.Days) > 42 {
		return false
	}
	for day, d := range s.Days {
		if _, err := time.Parse(time.DateOnly, day); err != nil || d.USD < 0 || d.USD > 1e6 || d.Tokens < 0 || d.Tokens > 1e12 {
			return false
		}
	}
	return true
}

type usageFile struct {
	Version int                  `json:"version"`
	Devices map[string]UsageDays `json:"devices"`
}

// UsageStore is shared by requests in the single server process.
type UsageStore struct {
	Path string
	mu   sync.Mutex
}

// Merge keeps daily high-water marks. A retry or a delayed older upload
// cannot double-count or undo usage. The client adds its own live counters.
func (s *UsageStore) Merge(in UsageSnapshot, now time.Time) (UsageDays, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if !in.Valid() {
		return nil, fmt.Errorf("invalid usage snapshot")
	}
	f := usageFile{Version: 1, Devices: map[string]UsageDays{}}
	if err := readJSONIfExists(s.Path, &f, "usage ledger"); err != nil {
		return nil, err
	}
	if f.Version != 1 || f.Devices == nil {
		return nil, fmt.Errorf("unsupported usage ledger")
	}
	for id, days := range f.Devices {
		if !(UsageSnapshot{id, days}).Valid() {
			return nil, fmt.Errorf("invalid usage ledger")
		}
	}
	if f.Devices[in.Device] == nil {
		f.Devices[in.Device] = UsageDays{}
	}
	local := f.Devices[in.Device]
	changed := false
	for day, d := range in.Days {
		old := local[day]
		next := UsageDay{max(old.USD, d.USD), max(old.Tokens, d.Tokens), old.Partial || d.Partial}
		if next != old {
			local[day] = next
			changed = true
		}
	}
	others, pruned, err := f.summarize(in.Device, now.UTC())
	if err != nil {
		return nil, err
	}
	if changed || pruned {
		return others, writeJSONAtomic(s.Path, &f, 0600)
	}
	return others, nil
}

func (f usageFile) summarize(device string, now time.Time) (UsageDays, bool, error) {
	totals := UsageDays{}
	start := now.AddDate(0, 0, -38).Format(time.DateOnly)
	end := now.AddDate(0, 0, 1).Format(time.DateOnly)
	pruned := false
	for id, days := range f.Devices {
		for day, d := range days {
			if day < start || day > end {
				delete(days, day)
				pruned = true
				continue
			}
			if id != device {
				old := totals[day]
				totals[day] = UsageDay{old.USD + d.USD, old.Tokens + d.Tokens, old.Partial || d.Partial}
			}
		}
		if len(days) == 0 {
			delete(f.Devices, id)
		}
	}
	if len(f.Devices) > 128 {
		return nil, false, fmt.Errorf("usage ledger full")
	}
	return totals, pruned, nil
}
