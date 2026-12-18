package replay

import (
	"bytes"
	"crypto/sha1"
	"encoding/binary"
	"fmt"
	"math"
	"testing"
)

func TestDecode(t *testing.T) {
	t.Run("legacy", func(t *testing.T) { testDecode(t, 2, 21) })
	t.Run("HEXIMA", func(t *testing.T) { testDecode(t, 3, 4132) })
}

func testDecode(t *testing.T, core float64, phases uint16) {
	var body bytes.Buffer
	write := func(v any) {
		if err := binary.Write(&body, binary.LittleEndian, v); err != nil {
			t.Fatal(err)
		}
	}
	body.WriteString("VSR4")
	write([4]uint32{1, 2, 0, 1})
	body.WriteByte(3)
	write(uint32(core))
	field := func(name string, x float64) { body.WriteString(name + "\x00\x00"); write(x) }
	field("core", core)
	if core == 3 {
		body.WriteString("settings\x00\x03")
		write(uint32(1))
		body.WriteString("gauge\x00\x03")
		write(uint32(4))
		field("version", 1)
		body.WriteString("model\x00\x01hexima\x00")
		field("heal", 7.5)
		body.WriteString("heal_ms\x00\x02")
		write(uint32(2))
		write(byte(0))
		write(50800.0)
		write(byte(0))
		write(89200.0)
	}
	body.WriteString("result\x00\x03")
	write(uint32(6))
	field("terminal_frame", 1)
	field("acrit", 2)
	for _, k := range []string{"crit", "great", "good", "miss"} {
		field(k, 0)
	}
	v := math.Nextafter(150, 200)
	write(Frame{US: 10, Rate: 1, Song: v, Judge: v, Phases: phases})
	write(Entry{0, 0, 0, 0, 0, 0, 0, 0, 1, 1, -1})
	write(Entry{0, 1, 0, 0, 0, 0, 0, 0, 1, 2, -1})
	write([5]float64{0, 10, 0, 1, 0})
	b := body.Bytes()
	data := append(b, fmt.Sprintf("%x\x00", sha1.Sum(b))...)
	r, err := Decode(data)
	if err != nil || r.Frames[0].Song != v || len(r.Ledger) != 2 || len(r.Decisions) != 0 || len(r.Changes) != 1 {
		t.Fatal(r, err)
	}
	if core == 3 {
		g := r.Meta.Child("settings").Child("gauge")
		times := g["heal_ms"].([]any)
		if r.Frames[0].Phases != phases || g.Num("heal") != 7.5 || len(times) != 2 || times[1] != 89200.0 {
			t.Fatal("lost HEXIMA schedule or phase order")
		}
	}
	for i := 0; i < len(data); i++ {
		if _, err := Decode(data[:i]); err == nil {
			t.Fatal("accepted prefix", i)
		}
	}
	data[len(b)-10] ^= 1
	if _, err := Decode(data); err == nil {
		t.Fatal("accepted bad checksum")
	}
}
