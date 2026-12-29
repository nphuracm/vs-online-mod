package main

import (
	"archive/zip"
	"bytes"
	"crypto/ecdh"
	"crypto/hpke"
	"crypto/rand"
	"strconv"
	"testing"
)

func fixture(t *testing.T, public []byte, parts ...[]byte) []byte {
	t.Helper()
	var b bytes.Buffer
	z := zip.NewWriter(&b)
	for i, p := range parts {
		w, err := z.CreateHeader(&zip.FileHeader{Name: strconv.Itoa(i), Method: zip.Store})
		if err != nil {
			t.Fatal(err)
		}
		if _, err = w.Write(p); err != nil {
			t.Fatal(err)
		}
	}
	if err := z.Close(); err != nil {
		t.Fatal(err)
	}
	key, err := ecdh.X25519().NewPublicKey(public)
	if err != nil {
		t.Fatal(err)
	}
	pk, err := hpke.NewDHKEMPublicKey(key)
	if err != nil {
		t.Fatal(err)
	}
	result, err := hpke.Seal(pk, hpke.HKDFSHA256(), hpke.AES256GCM(), []byte("VSOL/mount/1"), b.Bytes())
	if err != nil {
		t.Fatal(err)
	}
	return result
}

func TestUnpack(t *testing.T) {
	key, err := ecdh.X25519().GenerateKey(rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	sk, err := hpke.NewDHKEMPrivateKey(key)
	if err != nil {
		t.Fatal(err)
	}
	public := key.PublicKey().Bytes()
	data := bytes.Repeat([]byte{9}, (8<<20)-3)
	buf := fixture(t, public, []byte("abc"), nil, data)
	corrupt := bytes.Clone(buf)
	corrupt[len(corrupt)-1] ^= 1
	if unpack(sk, corrupt) != -1 || unpack(sk, buf[:40]) != -1 {
		t.Fatal("accepted damaged payload")
	}
	if n := unpack(sk, buf); n != 8<<20 || string(buf[:3]) != "abc" || !bytes.Equal(buf[3:n], data) {
		t.Fatal("wrong output", n)
	}
	if unpack(sk, fixture(t, public, data, []byte("1234"))) != -1 {
		t.Fatal("accepted oversized batch")
	}
	if unpack(sk, fixture(t, public, make([][]byte, 65)...)) != -1 {
		t.Fatal("accepted too many chunks")
	}
}
