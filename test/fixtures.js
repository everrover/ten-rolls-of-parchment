// Tiny but real media files for tests.
const box = (type, ...parts) => {
  const body = Buffer.concat(parts.map(part => Buffer.from(part)));
  const head = Buffer.alloc(8); head.writeUInt32BE(8 + body.length); head.write(type, 4, 'latin1');
  return Buffer.concat([head, body]);
};
/** An MP4 (or MOV with brand "qt  ") whose movie header says `seconds` long. moov is placed after mdat, like many cameras do. */
export function mp4(seconds, brand = 'isom') {
  const mvhd = Buffer.alloc(100); mvhd.writeUInt32BE(1000, 12); mvhd.writeUInt32BE(Math.round(seconds * 1000), 16);
  return new Uint8Array(Buffer.concat([box('ftyp', Buffer.from(brand.padEnd(4), 'latin1'), Buffer.alloc(8)), box('mdat', Buffer.alloc(64)), box('moov', box('mvhd', mvhd))]));
}
export const jpeg = () => new Uint8Array([0xff, 0xd8, 0xff, 0xe0, 0, 16, 0x4a, 0x46, 0x49, 0x46, 0, 1, 1, 0, 0, 1, 0, 1, 0, 0, 0xff, 0xd9]);
export const heic = () => new Uint8Array(Buffer.concat([Buffer.from([0, 0, 0, 24]), Buffer.from('ftypheic'), Buffer.alloc(16)]));
