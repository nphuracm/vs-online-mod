package main

import "C"
import (
	"archive/zip"
	"bytes"
	"crypto/ecdh"
	"crypto/hpke"
	"crypto/rand"
	"io"
	"strconv"
	"sync"
	"unsafe"
)

// Download Play stages only one folder at a time. No key crosses the GML ABI.
var session struct {
	sync.Mutex
	key hpke.PrivateKey
}

//export vsol_begin
func vsol_begin(address C.double) C.double {
	session.Lock()
	defer session.Unlock()
	session.key = nil
	if address == 0 {
		return 0
	}
	key, err := ecdh.X25519().GenerateKey(rand.Reader)
	if err != nil {
		return 0
	}
	session.key, err = hpke.NewDHKEMPrivateKey(key)
	if err != nil {
		return 0
	}
	copy(unsafe.Slice((*byte)(unsafe.Pointer(uintptr(address))), 32), key.PublicKey().Bytes())
	return 1
}

//export vsol_open
func vsol_open(address, size C.double) C.double {
	session.Lock()
	defer session.Unlock()
	if session.key == nil || address == 0 || !(size >= 48 && size <= 9<<20) {
		return -1
	}
	return C.double(unpack(session.key, unsafe.Slice((*byte)(unsafe.Pointer(uintptr(address))), int(size))))
}

// Replace the ciphertext buffer with the ordered chunks. GML checks the
// manifest, lengths and full file digests before publishing the mount.
func unpack(key hpke.PrivateKey, buf []byte) int {
	data, err := hpke.Open(key, hpke.HKDFSHA256(), hpke.AES256GCM(), []byte("VSOL/mount/1"), buf)
	if err != nil {
		return -1
	}
	defer clear(data)
	z, err := zip.NewReader(bytes.NewReader(data), int64(len(data)))
	if err != nil || len(z.File) < 1 || len(z.File) > 64 {
		return -1
	}
	n := 0
	for i, f := range z.File {
		if f.Name != strconv.Itoa(i) || f.Method != zip.Store || f.UncompressedSize64 > uint64(min(8<<20, len(buf))-n) {
			return -1
		}
		r, err := f.Open()
		if err != nil {
			return -1
		}
		m, err := io.ReadFull(r, buf[n:n+int(f.UncompressedSize64)])
		var extra [1]byte
		_, end := r.Read(extra[:])
		r.Close()
		if err != nil || end != io.EOF {
			return -1
		}
		n += m
	}
	return n
}

func main() {}
