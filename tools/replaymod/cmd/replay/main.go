package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"replaymod.local/tools/replay"
	"strconv"
)

func read(path string, limit int64) ([]byte, error) {
	f, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	b, err := io.ReadAll(io.LimitReader(f, limit+1))
	if int64(len(b)) > limit {
		return nil, errors.New("input too large")
	}
	return b, err
}
func load(path string) (*replay.Recording, error) {
	b, err := read(path, 128<<20)
	if err != nil {
		return nil, err
	}
	return replay.Decode(b)
}
func run(args []string) error {
	usage := errors.New("usage: replay inspect|validate|analyze|export FILE, replay compare FILE FILE, replay verify FILE CHART.vsb [BPM]")
	if len(args) < 2 {
		return usage
	}
	r, err := load(args[1])
	if err != nil {
		return err
	}
	out := json.NewEncoder(os.Stdout)
	switch args[0] {
	case "inspect":
		out.SetIndent("", "  ")
		return out.Encode(r.Meta)
	case "export":
		return out.Encode(r)
	case "validate":
		fmt.Printf("valid structure: %d frames, %d judgements\n", len(r.Frames), len(r.Ledger))
	case "analyze":
		var stalls, backsteps, heldPress, paused, unfocused int
		for i, f := range r.Frames {
			if f.Flags&1 != 0 {
				paused++
			}
			if f.Flags&2 != 0 {
				unfocused++
			}
			if i == 0 {
				continue
			}
			prev := r.Frames[i-1]
			if f.Song == prev.Song {
				stalls++
			}
			if f.Song < prev.Song {
				backsteps++
			}
			if prev.Slots&f.Slots&(f.Slots>>4)&15 != 0 {
				heldPress++
			}
		}
		return out.Encode(map[string]any{"frames": len(r.Frames), "judgements": len(r.Ledger), "elapsed_us": r.Frames[len(r.Frames)-1].US, "equal_clocks": stalls, "clock_reversals": backsteps, "press_while_held": heldPress, "paused": paused, "unfocused": unfocused})
	case "compare":
		if len(args) != 3 {
			return usage
		}
		other, err := load(args[2])
		if err != nil {
			return err
		}
		for i := 0; i < min(len(r.Ledger), len(other.Ledger)); i++ {
			if r.Ledger[i] != other.Ledger[i] {
				return fmt.Errorf("judgement %d: %v != %v", i, r.Ledger[i], other.Ledger[i])
			}
		}
		if len(r.Ledger) != len(other.Ledger) {
			return errors.New("different judgement counts")
		}
		fmt.Println("identical judgement ledgers")
	case "verify":
		if len(args) < 3 || len(args) > 4 {
			return usage
		}
		var bpm float64
		if len(args) == 4 {
			bpm, err = strconv.ParseFloat(args[3], 64)
			if err != nil {
				return err
			}
		}
		b, err := read(args[2], 64<<20)
		if err != nil {
			return err
		}
		c, err := replay.ReadChart(b, bpm, r.Meta.Child("environment").Num("op_mirror") == 1)
		if err != nil {
			return err
		}
		if err = replay.Verify(r, c); err != nil {
			return err
		}
		fmt.Printf("consistent: %d judgements\n", c.Count)
	default:
		return usage
	}
	return nil
}

func main() {
	if err := run(os.Args[1:]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		if errors.Is(err, replay.ErrUnsupported) {
			os.Exit(2)
		}
		os.Exit(1)
	}
}
