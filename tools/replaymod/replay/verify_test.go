package replay

import (
	"encoding/binary"
	"math"
	"testing"
)

func TestHoldRepressAndStalls(t *testing.T) {
	c := &Chart{Count: 4}
	c.lanes[0] = []note{{kind: 3, ms: 100, end: 500, interval: 200, ticks: 1}, {ms: 501}}
	frames := []Frame{{US: 0, Song: 100, Judge: 100, Rate: 1, Slots: 17, Phases: 12}, {US: 20, Song: 100, Judge: 100, Rate: 1, Slots: 1, Phases: 12}, {US: 60, Song: 300, Judge: 300, Rate: 1, Slots: 17, Phases: 12}, {US: 90, Song: 500, Judge: 500, Rate: 1, Slots: 17, Phases: 12}}
	for i := range frames {
		frames[i].Lanes = logical(frames[i].Slots)
	}
	r := &Recording{Frames: frames, Ledger: []Entry{
		{0, 0, 0, 3, 0, 0, 0, 0, 1, 1, -1},
		{2, 0, 0, 3, 1, 1, 0, 0, 1, 2, -1},
		{3, 0, 0, 3, 2, 0, 0, 0, 1, 3, -1},
		{3, 0, 1, 0, 0, 0, -1, 0, 1, 4, -1},
	}}
	e := engine{chart: c, recording: r, mode: "vanilla"}
	for i, f := range r.Frames {
		e.cursor, e.frame = i, f
		e.advanceHolds()
		e.notes()
	}
	if e.err != nil || e.ordinal != 4 {
		t.Fatalf("%d: %v", e.ordinal, e.err)
	}
}
func TestChart(t *testing.T) {
	data := []byte{'V', 'S', 'C', 1, 0, 192, 160, 162, 2, 163, 3, 164}
	data = binary.LittleEndian.AppendUint32(data, math.Float32bits(100))
	data = append(data, 166, 179, 1)
	data = binary.LittleEndian.AppendUint32(data, 600)
	data = append(data, 167, 161, 193)
	for n := 0; n < len(data); n++ {
		if _, err := ReadChart(data[:n], 100, true); err == nil {
			t.Fatalf("accepted prefix %d", n)
		}
	}
	c, err := ReadChart(data, 100, true)
	if err != nil || c.Count != 3 || len(c.lanes[0]) != 1 {
		t.Fatal(c, err)
	}
}
func TestIndependentVerification(t *testing.T) {
	c := &Chart{Count: 1, SHA256: "chart", Fingerprint: "notes"}
	c.lanes[0] = []note{{ms: 100}}
	result := Fields{
		"reason": "clear", "completed": 1.0, "terminal_frame": 1.0,
		"acrit": 1.0, "crit": 0.0, "great": 0.0, "good": 0.0, "miss": 0.0,
		"early": 0.0, "late": 0.0, "combo": 1.0, "max_combo": 1.0,
		"acc_score": 1010000.0, "ex_score": 3.0, "max_ex_score": 3.0,
	}
	meta := Fields{
		"core": 2.0, "game": "6.2.2.2", "ruleset": "vivid/6.2.2.2/vanilla/2",
		"sha256": Fields{"chart": c.SHA256}, "chart_fingerprint": c.Fingerprint,
		"song": Fields{"note_count": 1.0}, "result": result,
		"mapping": []any{0.0, 1.0, 2.0, 3.0, 0.0, 1.0, 2.0},
		"settings": Fields{
			"rate": 1.0, "autoplay": 0.0,
			"challenge": Fields{"soundscan_challenge": -1.0},
			"judge":     Fields{"blocking": "vanilla", "gauge_active": 0.0, "timings": []any{35.0, 70.0, 110.0, 150.0, 200.0}},
		},
	}
	r := &Recording{Meta: meta, Frames: []Frame{{Song: 100, Judge: 100, Rate: 1, Slots: 17, Lanes: logical(17), Phases: 21}}, Ledger: []Entry{{0, 0, 0, 0, 0, 0, 0, 0, 1, 1, -1}}}
	if err := Verify(r, c); err != nil {
		t.Fatal(err)
	}
	meta["core"] = 4.0
	meta["ruleset"] = "vivid/6.2.2.2/vanilla/4"
	delete(meta.Child("settings").Child("judge"), "gauge_active")
	g := Fields{"version": 1.0, "model": "none"}
	meta.Child("settings")["gauge"] = g
	if err := Verify(r, c); err != nil {
		t.Fatal(err)
	}
	meta["game"] = "diagnostic only"
	for _, ruleset := range []string{"vivid/6.2.2.2 [F3D3B703]\n/vanilla/4", "vivid/vanilla/4"} {
		meta["ruleset"] = ruleset
		if err := Verify(r, c); err != nil {
			t.Fatalf("%q: %v", ruleset, err)
		}
	}
	for _, ruleset := range []string{"vivid/bugfix/4", "vivid/old/vanilla/2", "other/vanilla/4", "vivid/4", "vivid/a/b/vanilla/4"} {
		meta["ruleset"] = ruleset
		if err := Verify(r, c); err != ErrUnsupported {
			t.Fatalf("expected unsupported ruleset for %q, got %v", ruleset, err)
		}
	}
	meta["ruleset"] = "vivid/vanilla/4"
	g["model"] = "hexima"
	r.Frames[0].Phases = 4321
	if err := Verify(r, c); err != ErrUnsupported {
		t.Fatalf("gauge must not pass ordinary verification: %v", err)
	}
	g["model"] = "none"
	if err := r.Validate(); err == nil {
		t.Fatal("accepted a healing phase without HEXIMA")
	}
	r.Frames[0].Phases = 21
	result["ex_score"] = 2.0
	if err := Verify(r, c); err == nil {
		t.Fatal("accepted forged score")
	}
	result["ex_score"] = 3.0
	r.Ledger[0][6] = 1
	if err := Verify(r, c); err == nil {
		t.Fatal("accepted wrong timing error")
	}
	r.Ledger[0][6] = 0
	r.Frames[0].Slots = 0
	if err := Verify(r, c); err == nil {
		t.Fatal("accepted inconsistent input mapping")
	}
}

func TestClockAndMask(t *testing.T) {
	if logical(2|2<<4) != 0x32*129 {
		t.Fatal("bumper mapping")
	}
	r := Recording{Frames: []Frame{{US: 1, Rate: 1, Phases: 12}, {US: 0, Rate: 1, Phases: 12}}}
	if r.Validate() == nil {
		t.Fatal("accepted time reversal")
	}
}
