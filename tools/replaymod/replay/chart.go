package replay

import (
	"crypto/sha1"
	"crypto/sha256"
	"encoding/binary"
	"errors"
	"fmt"
	"math"
	"slices"
)

type note struct {
	kind              int
	ms, end, interval float64
	ticks             int
}
type Chart struct {
	lanes               [7][]note
	Count               int
	SHA256, Fingerprint string
}

func (d *decoder) extra() float64 {
	var value float64
	for d.err == nil {
		tag := d.one()
		if tag == 0xa7 {
			break
		}
		id := d.one()
		var v float64
		switch tag {
		case 0xb0, 0xb7:
			v = float64(d.one())
		case 0xb1:
			v = float64(int8(d.one()))
		case 0xb2:
			v = float64(d.u32())
		case 0xb3:
			v = float64(int32(d.u32()))
		case 0xb6:
			v = float64(math.Float32frombits(d.u32()))
		case 0xb8:
			d.text()
		default:
			d.err = fmt.Errorf("unsupported chart value %x", tag)
		}
		if id == 1 {
			value = v
		}
	}
	return value
}

// ReadChart takes trusted chart bytes and the catalog BPM, before chart tempo changes.
func ReadChart(data []byte, bpm float64, mirror bool) (*Chart, error) {
	if len(data) < 7 || string(data[:6]) != "VSC\x01\x00\xc0" {
		return nil, errors.New("expected a V1 binary chart")
	}
	c := &Chart{SHA256: fmt.Sprintf("%x", sha256.Sum256(data))}
	d := decoder{rest: data[6:]}
	bpm *= 2
	for d.err == nil {
		opening := d.one()
		if opening == 0xc1 {
			break
		}
		if opening != 0xa0 {
			return nil, errors.New("invalid chart note")
		}
		lane, kind := 0, 0
		var ms, v float64
	fields:
		for d.err == nil {
			switch d.one() {
			case 0xa1:
				break fields
			case 0xa2:
				kind = int(d.one())
			case 0xa3:
				lane = int(d.one())
			case 0xa4:
				ms = float64(math.Float32frombits(d.u32()))
			case 0xa6:
				v = d.extra()
			default:
				return nil, errors.New("invalid chart field")
			}
		}
		if d.err != nil {
			break
		}
		if !finite(ms) || !finite(v) {
			return nil, errors.New("invalid chart time")
		}
		n := note{ms: ms}
		switch kind {
		case 0:
		case 1, 7, 8:
			lane += 4
			n.kind = map[int]int{1: 4, 7: 6, 8: 7}[kind]
		case 2:
			if !finite(bpm) || bpm <= 0 || v < ms {
				return nil, errors.New("hold requires a valid BPM and end")
			}
			n.kind = 3
			n.end = v
			n.interval = 60000 / bpm
			ticks := math.Floor(math.Max(0, v-ms-150) / n.interval)
			if ticks > 200000 {
				return nil, errors.New("too many ticks")
			}
			n.ticks = int(ticks)
			c.Count += 1 + n.ticks
		case 3:
			bpm = v
			continue
		case 6:
			n.kind = 5
		default:
			continue
		}
		if lane >= 7 || (lane >= 4 && (kind == 0 || kind == 2 || kind == 6)) {
			return nil, errors.New("invalid lane")
		}
		c.lanes[lane] = append(c.lanes[lane], n)
		c.Count++
		if c.Count > 200000 {
			return nil, errors.New("too many notes")
		}
	}
	if d.err != nil {
		return nil, d.err
	}
	if mirror {
		slices.Reverse(c.lanes[:4])
		slices.Reverse(c.lanes[4:])
	}
	h := sha1.New()
	for _, lane := range c.lanes {
		binary.Write(h, binary.LittleEndian, uint32(len(lane)))
		for _, n := range lane {
			h.Write([]byte{byte(n.kind)})
			binary.Write(h, binary.LittleEndian, n.ms)
			if n.kind == 3 {
				binary.Write(h, binary.LittleEndian, n.end)
				binary.Write(h, binary.LittleEndian, n.interval)
				binary.Write(h, binary.LittleEndian, uint32(n.ticks))
			}
		}
	}
	c.Fingerprint = fmt.Sprintf("%x", h.Sum(nil))
	return c, nil
}
