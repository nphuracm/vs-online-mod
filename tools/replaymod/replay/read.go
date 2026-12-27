// Package replay decodes VSR6 and checks observations without running GameMaker.
package replay

import (
	"bytes"
	"crypto/sha256"
	"encoding/binary"
	"errors"
	"math"
	"unicode/utf8"
)

type decoder struct {
	rest []byte
	err  error
}

func (d *decoder) take(n int) []byte {
	if n > len(d.rest) || d.err != nil {
		d.err = errors.New("truncated input")
		return make([]byte, n)
	}
	b := d.rest[:n]
	d.rest = d.rest[n:]
	return b
}
func (d *decoder) one() byte   { return d.take(1)[0] }
func (d *decoder) u32() uint32 { return binary.LittleEndian.Uint32(d.take(4)) }
func (d *decoder) text() string {
	n := bytes.IndexByte(d.rest, 0)
	if n < 0 || n > 4096 || !utf8.Valid(d.rest[:n]) {
		d.err = errors.New("invalid string")
		return ""
	}
	return string(d.take(n + 1)[:n])
}
func finite(f float64) bool { return !math.IsNaN(f) && !math.IsInf(f, 0) }
func (d *decoder) value(depth int) any {
	if depth > 8 || d.err != nil {
		d.err = errors.New("invalid metadata")
		return nil
	}
	tag := d.one()
	switch tag {
	case 0:
		v := math.Float64frombits(binary.LittleEndian.Uint64(d.take(8)))
		if !finite(v) {
			d.err = errors.New("nonfinite value")
		}
		return v
	case 1:
		return d.text()
	case 2, 3:
		n := d.u32()
		if n > 4096 {
			d.err = errors.New("excess fields")
			return nil
		}
		if tag == 2 {
			a := make([]any, n)
			for i := range a {
				if d.err != nil {
					break
				}
				a[i] = d.value(depth + 1)
			}
			return a
		}
		m := Fields{}
		for ; n > 0 && d.err == nil; n-- {
			key := d.text()
			if _, ok := m[key]; ok {
				d.err = errors.New("duplicate field")
				break
			}
			m[key] = d.value(depth + 1)
		}
		return m
	}
	d.err = errors.New("unknown metadata tag")
	return nil
}

func (d *decoder) f64() float64 { return math.Float64frombits(binary.LittleEndian.Uint64(d.take(8))) }
func (d *decoder) u16() uint16  { return binary.LittleEndian.Uint16(d.take(2)) }

func (d *decoder) frame(prev Frame, key bool) Frame {
	mask := byte(63)
	if key {
		prev.US = d.f64()
	} else {
		mask = d.one()
		delta, n := binary.Uvarint(d.rest)
		if mask > 63 || n <= 0 || n > 6 || delta > 86400000000 || (n > 1 && d.rest[n-1] == 0) {
			d.err = errors.New("invalid frame delta")
			return Frame{}
		}
		d.rest = d.rest[n:]
		prev.US += float64(delta)
	}
	prev.Song, prev.Judge = d.f64(), d.f64()
	if mask&1 != 0 {
		prev.Rate = d.f64()
	}
	if mask&2 != 0 {
		prev.Offset = d.f64()
	}
	if mask&4 != 0 {
		prev.Slots = d.u16()
	}
	if mask&8 != 0 {
		prev.Lanes = d.u32()
	}
	if mask&16 != 0 {
		prev.Flags = d.one()
	}
	if mask&32 != 0 {
		prev.Phases = d.u16()
	}
	return prev
}

func (d *decoder) hit() Entry {
	frame, id, note, piece := d.u32(), d.one(), d.u32(), d.u32()
	err, grade := d.f64(), d.one()
	return Entry{float64(frame), float64(id & 7), float64(note), float64(id >> 3 & 7), float64(id >> 6), float64(piece), err, float64(grade & 7), float64(grade >> 3), float64(d.u32()), d.f64()}
}

func Decode(data []byte) (*Recording, error) {
	if len(data) < 53 || len(data) > 128<<20 || string(data[:4]) != "VSR6" {
		return nil, errors.New("expected plaintext VSR6")
	}
	body := data[:len(data)-sha256.Size]
	if digest := sha256.Sum256(body); !bytes.Equal(data[len(body):], digest[:]) {
		return nil, errors.New("checksum mismatch")
	}
	d := decoder{rest: body[4:]}
	nf, nj, nd, nc := d.u32(), d.u32(), d.u32(), d.u32()
	if nf == 0 || nf > 1000000 || nj > 200000 || nd > 200000 || nc > nf {
		return nil, errors.New("invalid section counts")
	}
	meta := decoder{rest: d.rest[:min(len(d.rest), 1048556)]}
	before := len(meta.rest)
	m, ok := meta.value(0).(Fields)
	if !ok || meta.err != nil || m.Num("core") != 4 {
		return nil, errors.New("invalid metadata")
	}
	d.take(before - len(meta.rest))
	size := len(d.rest) - int(nj*34+nd*6+nc*29)
	if size < int(nf*18+31*((nf+255)/256)) || size > int(nf*49) {
		return nil, errors.New("invalid section size")
	}
	frames := decoder{rest: d.take(size)}
	r := &Recording{m, make([]Frame, nf), make([]Entry, nj), make([][3]float64, nd), make([][5]float64, nc)}
	var prev Frame
	for i := range r.Frames {
		prev = frames.frame(prev, i%256 == 0)
		if frames.err != nil {
			return nil, frames.err
		}
		r.Frames[i] = prev
	}
	if len(frames.rest) != 0 {
		return nil, errors.New("trailing frame data")
	}
	for i := range r.Ledger {
		r.Ledger[i] = d.hit()
	}
	for i := range r.Decisions {
		r.Decisions[i] = [3]float64{float64(d.u32()), float64(d.one()), float64(d.one())}
	}
	for i := range r.Changes {
		r.Changes[i] = [5]float64{float64(d.u32()), d.f64(), float64(d.one()), d.f64(), d.f64()}
	}
	if d.err != nil || len(d.rest) != 0 {
		return nil, errors.New("invalid observations")
	}
	if err := r.Validate(); err != nil {
		return nil, err
	}
	return r, nil
}
