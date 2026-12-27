package replay

import (
	"errors"
	"fmt"
	"math"
)

type Frame struct {
	US, Song, Judge, Rate, Offset float64
	Slots                         uint16
	Lanes                         uint32
	Flags                         uint8
	Phases                        uint16
}

type Entry [11]float64
type Fields map[string]any
type Recording struct {
	Meta      Fields
	Frames    []Frame
	Ledger    []Entry
	Decisions [][3]float64
	Changes   [][5]float64
}

func (m Fields) Child(key string) Fields { v, _ := m[key].(Fields); return v }
func (m Fields) Num(key string) float64 {
	v, ok := m[key].(float64)
	if !ok {
		return math.NaN()
	}
	return v
}
func (m Fields) Text(key string) string { v, _ := m[key].(string); return v }

func (r *Recording) Validate() error {
	if len(r.Frames) == 0 {
		return errors.New("no frames")
	}
	limit := uint16(3)
	if r.Meta.Num("core") == 4 {
		g := r.Meta.Child("settings").Child("gauge")
		if g.Num("version") != 1 {
			return errors.New("unsupported gauge version")
		}
		switch g.Text("model") {
		case "none", "standard", "course_classic", "course_delta", "horizon", "apocalypse":
		case "hexima":
			limit = 4
		default:
			return errors.New("unsupported gauge model")
		}
	}
	var prev float64
	for i, f := range r.Frames {
		if !finite(f.US) || math.Trunc(f.US) != f.US || f.US < prev || f.US > 86400000000 || !finite(f.Song) || !finite(f.Offset) || !finite(f.Judge) || !(f.Rate > 0 && f.Rate <= 10) || f.Judge != f.Song-float64(f.Rate*f.Offset) || f.Slots >= 4096 || f.Lanes >= 1<<21 || f.Flags >= 16 {
			return fmt.Errorf("invalid frame %d", i)
		}
		prev = f.US
		var seen uint
		for order := f.Phases; order != 0; order /= 10 {
			phase := order % 10
			if phase < 1 || phase > limit || seen&(1<<phase) != 0 {
				return fmt.Errorf("invalid phase at frame %d", i)
			}
			seen |= 1 << phase
		}
		if f.Flags&9 == 0 && seen&6 != 6 {
			return fmt.Errorf("missing phase at frame %d", i)
		}
	}
	for t, n := range []int{len(r.Ledger), len(r.Decisions), len(r.Changes)} {
		last := 0.0
		for i := 0; i < n; i++ {
			var row []float64
			switch t {
			case 0:
				row = r.Ledger[i][:]
			case 1:
				row = r.Decisions[i][:]
			case 2:
				row = r.Changes[i][:]
			}
			for _, x := range row {
				if !finite(x) {
					return errors.New("nonfinite observation")
				}
			}
			if row[0] < last || row[0] >= float64(len(r.Frames)) || math.Trunc(row[0]) != row[0] {
				return fmt.Errorf("invalid observation ordinal %d:%d", t, i)
			}
			last = row[0]
			if t == 0 {
				for k, limit := range [...]float64{1000000, 6, 200000, 7, 2, 200000, -1, 4, 1, 200000} {
					if limit >= 0 && (row[k] < 0 || row[k] > limit || math.Trunc(row[k]) != row[k]) {
						return fmt.Errorf("invalid judgement %d", i)
					}
				}
			} else if t == 1 {
				if row[1] != 10 || row[2] < 0 || row[2] > 100 || math.Trunc(row[2]) != row[2] {
					return errors.New("invalid decision")
				}
			} else {
				f := r.Frames[int(row[0])]
				if row[1] != f.US || row[2] != float64(f.Flags) || row[3] != f.Rate || row[4] != f.Offset {
					return errors.New("context mismatch")
				}
			}
		}
	}
	res := r.Meta.Child("result")
	if res.Num("terminal_frame") != float64(len(r.Frames)) || res.Num("acrit")+res.Num("crit")+res.Num("great")+res.Num("good")+res.Num("miss") != float64(len(r.Ledger)) {
		return errors.New("incomplete result")
	}
	return nil
}
