package replay

import (
	"errors"
	"fmt"
	"math"
	"strings"
)

var ErrUnsupported = errors.New("unsupported ruleset")

type hold struct {
	index, piece int
	held         bool
}
type engine struct {
	chart                                     *Chart
	recording                                 *Recording
	mode                                      string
	next                                      [7]int
	last                                      [7]float64
	holds                                     [4][]hold
	cursor, ordinal, combo, peak, early, late int
	counts                                    [5]int
	frame                                     Frame
	err                                       error
}

func bit(v bool) float64 {
	if v {
		return 1
	}
	return 0
}
func (e *engine) emit(i, index, part, piece int, ms float64, grade int, early bool) {
	if e.err != nil {
		return
	}
	if grade == 4 {
		e.combo = 0
	} else if grade != 3 {
		e.combo++
		e.peak = max(e.peak, e.combo)
	}
	if grade > 0 && grade < 4 {
		if early {
			e.early++
		} else {
			e.late++
		}
	}
	e.counts[grade]++
	n := e.chart.lanes[i][index]
	got := Entry{float64(e.cursor), float64(i), float64(index), float64(n.kind), float64(part), float64(piece), e.frame.Judge - ms, float64(grade), bit(early), float64(e.combo), -1}
	if e.ordinal >= len(e.recording.Ledger) || got != e.recording.Ledger[e.ordinal] {
		var observed any
		if e.ordinal < len(e.recording.Ledger) {
			observed = e.recording.Ledger[e.ordinal]
		}
		e.err = fmt.Errorf("frame %d judgement %d: computed %v, recorded %v", e.cursor, e.ordinal, got, observed)
	}
	e.ordinal++
}
func (e *engine) held(i int) bool { return e.frame.Lanes&(1<<i) != 0 }

func (e *engine) advanceHolds() {
	for i, hs := range e.holds {
		active := hs[:0]
		for _, h := range hs {
			n := e.chart.lanes[i][h.index]
			down := e.held(i)
			for h.piece <= n.ticks {
				ms := n.ms + float64(h.piece)*n.interval
				delta := ms - e.frame.Judge
				if down && delta > 0 || !down && delta >= -200 {
					break
				}
				grade := 4
				if down {
					grade = 0
				}
				e.emit(i, h.index, 1, h.piece, ms, grade, down)
				h.piece++
			}
			remaining := n.end - e.frame.Judge
			if h.held && (!down || remaining <= 0) {
				h.held = false
				grade := 0
				if remaining > 150 {
					grade = 3
				}
				e.emit(i, h.index, 2, 0, n.end, grade, true)
			}
			if remaining > 0 || h.piece <= n.ticks {
				active = append(active, h)
			}
		}
		e.holds[i] = active
	}
}

var links = [7][]int{{4}, {4, 5}, {5, 6}, {6}, {0, 1, 5}, {1, 2, 4, 6}, {2, 3, 5}}

func (e *engine) nextMS(i int) float64 {
	if e.next[i] >= len(e.chart.lanes[i]) {
		return math.Inf(1)
	}
	return e.chart.lanes[i][e.next[i]].ms
}
func (e *engine) notes() {
	var blocked [7]bool
	for i, lane := range e.chart.lanes {
		if i >= 4 {
			e.last[i] = math.Max(e.last[i-4], e.last[i-3])
		} else if e.held(i) {
			e.last[i] = e.frame.Judge
		}
		for e.next[i] < len(lane) {
			j := e.next[i]
			n := lane[j]
			grade := 4
			delta := n.ms - e.frame.Judge
			expire := -200.0
			switch n.kind {
			case 3:
				expire = -150
			case 5, 6:
				expire = math.Inf(1)
				if e.last[i] < n.ms-35 {
					grade = 0
					expire = -35
				}
			}
			if delta > expire {
				break
			}
			e.emit(i, j, 0, 0, n.ms, grade, false)
			if n.kind == 3 {
				e.emit(i, j, 2, 0, n.end, 4, true)
				e.holds[i] = append(e.holds[i], hold{j, 1, false})
			}
			e.next[i]++
		}
		src := e.nextMS(i)
		if e.mode == "vanilla" {
			if i >= 4 {
				for _, dst := range []int{i - 4, i - 3} {
					target := e.nextMS(dst)
					blocked[dst] = blocked[dst] || src <= target
					blocked[i] = blocked[i] || src > target
				}
			}
		} else if !math.IsInf(src, 1) {
			for _, dst := range links[i] {
				target := e.nextMS(dst)
				blocked[dst] = blocked[dst] || src < target || (e.mode == "bugfix" && dst < 4 && src == target)
			}
		}
	}
	for i, lane := range e.chart.lanes {
		j := e.next[i]
		if blocked[i] || j >= len(lane) || e.frame.Lanes&(128<<i) == 0 {
			continue
		}
		n := lane[j]
		dist := n.ms - e.frame.Judge
		early := dist >= 0
		grade := 0
		switch n.kind {
		case 0, 7:
			switch a := math.Abs(dist); {
			case a <= 35:
			case a <= 70:
				grade = 1
			case a <= 110:
				grade = 2
			case a <= 150:
				grade = 3
			case a <= 200:
				grade = 3
				if early {
					grade = 4
				}
			default:
				continue
			}
		case 3:
			if dist > 150 {
				continue
			}
			e.holds[i] = append(e.holds[i], hold{j, 1, true})
		case 4:
			if dist > 200 {
				continue
			}
		default:
			continue
		}
		e.emit(i, j, 0, 0, n.ms, grade, early)
		e.next[i]++
	}
}

func logical(slots uint16) uint32 {
	var lanes uint32
	for p := 0; p < 3; p++ {
		keys := uint32(slots>>(4*p)) & 15
		lanes |= (keys | ((keys|keys>>1)&7)<<4) << (7 * p)
	}
	return lanes
}

func matchesRuleset(ruleset, mode, revision string) bool {
	parts := strings.Split(ruleset, "/")
	n := len(parts)
	// Legacy recordings include a display version between "vivid" and the mode.
	return (n == 3 || n == 4) && parts[0] == "vivid" && parts[n-2] == mode && parts[n-1] == revision
}

// Verify checks ordinary, non-gauge plays. The caller supplies trusted chart data.
func Verify(r *Recording, c *Chart) error {
	if err := r.Validate(); err != nil {
		return err
	}
	m := r.Meta
	s := m.Child("settings")
	judge := s.Child("judge")
	mode := judge.Text("blocking")
	revision := "2"
	active := judge.Num("gauge_active") != 0
	if m.Num("core") == 4 {
		revision = "4"
		active = s.Child("gauge").Text("model") != "none"
	} else if m.Num("core") != 2 {
		return ErrUnsupported
	}
	if (mode != "vanilla" && mode != "bugfix" && mode != "bugfix_legacy") ||
		!matchesRuleset(m.Text("ruleset"), mode, revision) ||
		active || s.Num("autoplay") != 0 || s.Num("rate") != 1 ||
		s.Child("challenge").Num("soundscan_challenge") > 0 || len(r.Decisions) != 0 || m.Child("sha256").Text("mods") != "" {
		return ErrUnsupported
	}
	timing, _ := judge["timings"].([]any)
	if len(timing) != 5 {
		return ErrUnsupported
	}
	for i, v := range []float64{35, 70, 110, 150, 200} {
		if timing[i] != v {
			return ErrUnsupported
		}
	}
	mapping, _ := m["mapping"].([]any)
	if len(mapping) != 7 {
		return ErrUnsupported
	}
	for i, v := range mapping {
		if v != float64(i%4) {
			return ErrUnsupported
		}
	}
	if c.Count <= 0 || !strings.EqualFold(m.Child("sha256").Text("chart"), c.SHA256) || !strings.EqualFold(m.Text("chart_fingerprint"), c.Fingerprint) || m.Child("song").Num("note_count") != float64(c.Count) {
		return errors.New("chart mismatch")
	}
	e := engine{chart: c, recording: r, mode: mode}
	for i := range e.last {
		e.last[i] = math.Inf(-1)
	}
	for i, f := range r.Frames {
		if f.Rate != 1 || f.Flags&8 != 0 {
			return ErrUnsupported
		}
		if logical(f.Slots) != f.Lanes {
			return fmt.Errorf("frame %d: input mapping mismatch", i)
		}
		e.cursor, e.frame = i, f
		switch f.Phases {
		case 0:
			if f.Flags&1 == 0 {
				return fmt.Errorf("frame %d: missing Step", i)
			}
		case 12:
			e.advanceHolds()
			e.notes()
		case 21:
			e.notes()
			e.advanceHolds()
		default:
			return fmt.Errorf("frame %d: invalid phase order", i)
		}
		if e.err != nil {
			return e.err
		}
	}
	if e.ordinal != len(r.Ledger) || e.ordinal != c.Count {
		return fmt.Errorf("computed %d judgements, recorded %d, chart %d", e.ordinal, len(r.Ledger), c.Count)
	}
	result := m.Child("result")
	if result.Text("reason") != "clear" || result.Num("completed") != 1 {
		return errors.New("completion mismatch")
	}
	for i, key := range []string{"acrit", "crit", "great", "good", "miss"} {
		if result.Num(key) != float64(e.counts[i]) {
			return fmt.Errorf("%s mismatch", key)
		}
	}
	for key, v := range map[string]int{"early": e.early, "late": e.late, "max_combo": e.peak, "combo": e.combo, "ex_score": 3*e.counts[0] + 2*e.counts[1] + e.counts[2], "max_ex_score": 3 * c.Count} {
		if result.Num(key) != float64(v) {
			return fmt.Errorf("%s mismatch", key)
		}
	}
	score := (1.01*float64(e.counts[0]) + float64(e.counts[1]) + 0.75*float64(e.counts[2]) + 0.5*float64(e.counts[3])) * (1000000 / float64(c.Count))
	if result.Num("acc_score") != score {
		return fmt.Errorf("score mismatch: computed %.17g", score)
	}
	return nil
}
