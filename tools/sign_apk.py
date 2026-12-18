#!/usr/bin/env python3
"""Firma un APK con lo schema di firma v2 di Android (Android 7 e successivi), senza Android SDK.

Uso: python3 tools/sign_apk.py ingresso.apk uscita.apk release.keystore PASSWORD

Il keystore è un PKCS12 creato con:
  keytool -genkeypair -keystore release.keystore -storetype PKCS12 -alias uwar \
          -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Ukrainian Warfare"
"""
import hashlib
import struct
import sys

from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import padding
from cryptography.hazmat.primitives.serialization import pkcs12

MAGIC = b"APK Sig Block 42"
V2_ID = 0x7109871A
RSA_PKCS1_SHA256 = 0x0103
CHUNK = 1 << 20


def lp(b: bytes) -> bytes:
    """Blocco preceduto dalla sua lunghezza (uint32 little endian)."""
    return struct.pack("<I", len(b)) + b


def find_eocd(data: bytes) -> int:
    i = data.rfind(b"PK\x05\x06", max(0, len(data) - 65557))
    if i < 0:
        sys.exit("File zip non valido: manca la fine della directory centrale")
    return i


def content_digest(sections) -> bytes:
    digests = []
    for sec in sections:
        for i in range(0, len(sec), CHUNK):
            ch = sec[i:i + CHUNK]
            digests.append(hashlib.sha256(b"\xa5" + struct.pack("<I", len(ch)) + ch).digest())
    return hashlib.sha256(b"\x5a" + struct.pack("<I", len(digests)) + b"".join(digests)).digest()


def main() -> None:
    src, dst, ks_path, password = sys.argv[1:5]
    data = open(src, "rb").read()
    eocd = find_eocd(data)
    cd_size, cd_off = struct.unpack("<II", data[eocd + 12:eocd + 20])
    if data[cd_off - 16:cd_off] == MAGIC:
        sys.exit("L'APK è già firmato: esporta una versione non firmata")
    entries, cdir, end = data[:cd_off], data[cd_off:cd_off + cd_size], data[eocd:]

    key, cert, _ = pkcs12.load_key_and_certificates(open(ks_path, "rb").read(), password.encode())
    cert_der = cert.public_bytes(serialization.Encoding.DER)
    pub_der = key.public_key().public_bytes(serialization.Encoding.DER, serialization.PublicFormat.SubjectPublicKeyInfo)

    # L'impronta si calcola come se il blocco di firma non ci fosse ancora: la fine della
    # directory centrale punta già all'inizio del futuro blocco (che sta dove ora inizia la directory).
    digest = content_digest([entries, cdir, end])
    signed_data = (
        lp(lp(struct.pack("<I", RSA_PKCS1_SHA256) + lp(digest)))
        + lp(lp(cert_der))
        + lp(b"")
    )
    signature = key.sign(signed_data, padding.PKCS1v15(), hashes.SHA256())
    signer = lp(signed_data) + lp(lp(struct.pack("<I", RSA_PKCS1_SHA256) + lp(signature))) + lp(pub_der)
    value = lp(lp(signer))
    pairs = struct.pack("<Q", 4 + len(value)) + struct.pack("<I", V2_ID) + value
    size = len(pairs) + 8 + 16
    block = struct.pack("<Q", size) + pairs + struct.pack("<Q", size) + MAGIC

    new_end = end[:16] + struct.pack("<I", cd_off + len(block)) + end[20:]
    with open(dst, "wb") as f:
        f.write(entries + block + cdir + new_end)
    print(f"Firmato: {dst} ({len(entries) + len(block) + len(cdir) + len(new_end)} byte)")


if __name__ == "__main__":
    main()
