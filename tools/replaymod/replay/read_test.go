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
	var body bytes.Buffer
	write := func(v any) {
		if err := binary.Write(&body, binary.LittleEndian, v); err != nil {
			t.Fatal(err)
		}
	}
	body.WriteString("VSR4")
	write([4]uint32{1, 2, 0, 1})
	body.WriteByte(3)
	write(uint32(2))
	field := func(name string, x float64) { body.WriteString(name + "\x00\x00"); write(x) }
	field("core", 2)
	body.WriteString("result\x00\x03")
	write(uint32(6))
	field("terminal_frame", 1)
	field("acrit", 2)
	for _, k := range []string{"crit", "great", "good", "miss"} {
		field(k, 0)
	}
	v := math.Nextafter(150, 200)
	write(Frame{US: 10, Rate: 1, Song: v, Judge: v, Phases: 21})
	write(Entry{0, 0, 0, 0, 0, 0, 0, 0, 1, 1, -1})
	write(Entry{0, 1, 0, 0, 0, 0, 0, 0, 1, 2, -1})
	write([5]float64{0, 10, 0, 1, 0})
	b := body.Bytes()
	data := append(b, fmt.Sprintf("%x\x00", sha1.Sum(b))...)
	r, err := Decode(data)
	if err != nil || r.Frames[0].Song != v || len(r.Ledger) != 2 || len(r.Decisions) != 0 || len(r.Changes) != 1 {
		t.Fatal(r, err)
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
