// Package replay decodes VSR4 and checks observations without running GameMaker.
package replay

import (
	"bytes"
	"crypto/sha1"
	"encoding/binary"
	"errors"
	"fmt"
	"math"
	"strings"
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
		if n > 256 {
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

func Decode(data []byte) (*Recording, error) {
	if len(data) < 62 || len(data) > 128<<20 || string(data[:4]) != "VSR4" {
		return nil, errors.New("expected plaintext VSR4")
	}
	body := data[:len(data)-41]
	if data[len(data)-1] != 0 || !strings.EqualFold(string(data[len(body):len(body)+40]), fmt.Sprintf("%x", sha1.Sum(body))) {
		return nil, errors.New("checksum mismatch")
	}
	d := decoder{rest: body[4:]}
	nf, nj, nd, nc := d.u32(), d.u32(), d.u32(), d.u32()
	if nf == 0 || nf > 1000000 || nj > 200000 || nd > 200000 || nc > nf {
		return nil, errors.New("invalid section counts")
	}
	size := len(d.rest) - int(nf*49+nj*88+nd*24+nc*40)
	if size <= 0 || size > 65516 {
		return nil, errors.New("invalid section length")
	}
	meta := decoder{rest: d.take(size)}
	m, ok := meta.value(0).(Fields)
	if !ok || meta.err != nil || len(meta.rest) != 0 || (m.Num("core") != 2 && m.Num("core") != 3) {
		return nil, errors.New("invalid metadata")
	}
	r := &Recording{m, make([]Frame, nf), make([]Entry, nj), make([][3]float64, nd), make([][5]float64, nc)}
	b := bytes.NewReader(d.rest)
	for _, section := range []any{r.Frames, r.Ledger, r.Decisions, r.Changes} {
		if err := binary.Read(b, binary.LittleEndian, section); err != nil {
			return nil, err
		}
	}
	if err := r.Validate(); err != nil {
		return nil, err
	}
	return r, nil
}
