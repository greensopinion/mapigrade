import 'dart:typed_data';

/// The SHA-256 of [bytes] in lower-case hexadecimal.
///
/// The package doesn't depend on `package:crypto`, because every application
/// would then resolve it (design D500 of the name-android-ffi-frames change).
String sha256Hex(Uint8List bytes) {
  const blockSize = 64;
  final tailSize = (bytes.length % blockSize) < 56 ? blockSize : 2 * blockSize;
  final fullBlocks = bytes.length ~/ blockSize;
  final rest = Uint8List.sublistView(bytes, fullBlocks * blockSize);
  final tail = Uint8List(tailSize)
    ..setAll(0, rest)
    ..[rest.length] = 0x80;
  ByteData.sublistView(tail).setUint64(tailSize - 8, bytes.length * 8);

  final state = Uint32List.fromList(_initialState);
  final schedule = Uint32List(64);
  final data = ByteData.sublistView(bytes);
  for (var i = 0; i < fullBlocks; i++) {
    _addBlock(state, schedule, data, i * blockSize);
  }
  final tailData = ByteData.sublistView(tail);
  for (var offset = 0; offset < tailSize; offset += blockSize) {
    _addBlock(state, schedule, tailData, offset);
  }
  return [for (final word in state) word.toRadixString(16).padLeft(8, '0')]
      .join();
}

void _addBlock(Uint32List state, Uint32List w, ByteData data, int offset) {
  for (var i = 0; i < 16; i++) {
    w[i] = data.getUint32(offset + i * 4);
  }
  for (var i = 16; i < 64; i++) {
    final a = w[i - 15];
    final b = w[i - 2];
    final s0 = _rotate(a, 7) ^ _rotate(a, 18) ^ (a >> 3);
    final s1 = _rotate(b, 17) ^ _rotate(b, 19) ^ (b >> 10);
    w[i] = w[i - 16] + s0 + w[i - 7] + s1;
  }
  var [a, b, c, d, e, f, g, h] = state;
  for (var i = 0; i < 64; i++) {
    final s1 = _rotate(e, 6) ^ _rotate(e, 11) ^ _rotate(e, 25);
    final choice = (e & f) ^ (~e & g);
    final t1 = h + s1 + choice + _roundConstants[i] + w[i];
    final s0 = _rotate(a, 2) ^ _rotate(a, 13) ^ _rotate(a, 22);
    final majority = (a & b) ^ (a & c) ^ (b & c);
    h = g;
    g = f;
    f = e;
    e = (d + t1) & _mask;
    d = c;
    c = b;
    b = a;
    a = (t1 + s0 + majority) & _mask;
  }
  for (final (i, value) in [a, b, c, d, e, f, g, h].indexed) {
    state[i] += value;
  }
}

const _mask = 0xffffffff;

int _rotate(int word, int count) =>
    ((word >> count) | (word << (32 - count))) & _mask;

const _initialState = [
  0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, //
  0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
];

const _roundConstants = [
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, //
  0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
  0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
  0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
  0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc,
  0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7,
  0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
  0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
  0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
  0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3,
  0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5,
  0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
  0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
  0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];
