// Photo/video checks for short entries. Types come from the file's own bytes, never from its name or a header.
import { MAX_VIDEO_SECONDS } from '../lib/domain.js';

export const PHOTO_LIMIT = 20 * 1024 * 1024;   // per photo
export const VIDEO_LIMIT = 300 * 1024 * 1024;  // one video
export const TYPES = {
  jpg: { type: 'photo', mime: 'image/jpeg' },
  png: { type: 'photo', mime: 'image/png' },
  webp: { type: 'photo', mime: 'image/webp' },
  gif: { type: 'photo', mime: 'image/gif' },
  mp4: { type: 'video', mime: 'video/mp4' },
  mov: { type: 'video', mime: 'video/quicktime' },
};
const fail = message => { throw Object.assign(new Error(message), { status: 400 }); };
const ascii = (bytes, start, length) => String.fromCharCode(...bytes.subarray(start, start + length));

/** Returns the extension for supported photos and videos, or null. */
export function sniff(bytes) {
  if (bytes.length < 12) return null;
  if (bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff) return 'jpg';
  if (ascii(bytes, 0, 8) === '\x89PNG\r\n\x1a\n') return 'png';
  if (ascii(bytes, 0, 4) === 'RIFF' && ascii(bytes, 8, 4) === 'WEBP') return 'webp';
  if (ascii(bytes, 0, 4) === 'GIF8') return 'gif';
  if (ascii(bytes, 4, 4) === 'ftyp') {
    const brand = ascii(bytes, 8, 4);
    if (['heic', 'heix', 'mif1', 'msf1', 'avif'].includes(brand)) return null; // HEIC/AVIF photos: browsers can't show them everywhere
    return brand === 'qt  ' ? 'mov' : 'mp4';
  }
  return null;
}

/**
 * Duration in seconds of an MP4 or QuickTime file, or null if it can't be read. Uses the movie header (moov/mvhd); when that
 * says 0 (fragmented files from a browser recorder can), it uses mvex/mehd, or adds up the sample durations of every fragment.
 */
export function videoDuration(bytes) {
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const u32 = at => view.getUint32(at), u64 = at => Number(view.getBigUint64(at));
  const boxes = (start, end) => {
    const list = [];
    let at = start;
    while (at + 8 <= end) {
      let size = u32(at), header = 8;
      const type = ascii(bytes, at + 4, 4);
      if (size === 1) { if (at + 16 > end) break; size = u64(at + 8); header = 16; }
      else if (size === 0) size = end - at;
      if (size < header || at + size > end) break;
      list.push({ type, start: at + header, end: at + size });
      at += size;
    }
    return list;
  };
  const child = (box, type) => box && boxes(box.start, box.end).find(item => item.type === type);
  const top = boxes(0, bytes.length);
  const moov = top.find(box => box.type === 'moov');
  if (!moov) return null;
  const mvhd = child(moov, 'mvhd');
  if (!mvhd || mvhd.end - mvhd.start < 20) return null;
  const v1 = bytes[mvhd.start] === 1;
  const timescale = u32(mvhd.start + (v1 ? 20 : 12));
  if (!timescale) return null;
  const header = v1 ? u64(mvhd.start + 24) : u32(mvhd.start + 16);
  if (header && header !== 0xffffffff) return header / timescale;
  // Fragmented MP4: the overall length from mehd, otherwise the sum of fragment sample durations per track.
  const mvex = child(moov, 'mvex'), mehd = child(mvex, 'mehd');
  if (mehd) { const value = bytes[mehd.start] === 1 ? u64(mehd.start + 4) : u32(mehd.start + 4); if (value) return value / timescale; }
  const tracks = new Map();
  for (const trak of boxes(moov.start, moov.end).filter(box => box.type === 'trak')) {
    const tkhd = child(trak, 'tkhd'), mdhd = child(child(trak, 'mdia'), 'mdhd');
    if (!tkhd || !mdhd) continue;
    const id = u32(tkhd.start + (bytes[tkhd.start] === 1 ? 20 : 12));
    tracks.set(id, { timescale: u32(mdhd.start + (bytes[mdhd.start] === 1 ? 20 : 12)), fallback: 0, total: 0 });
  }
  for (const trex of mvex ? boxes(mvex.start, mvex.end).filter(box => box.type === 'trex') : []) {
    const track = tracks.get(u32(trex.start + 4));
    if (track) track.fallback = u32(trex.start + 12);
  }
  for (const moof of top.filter(box => box.type === 'moof')) {
    for (const traf of boxes(moof.start, moof.end).filter(box => box.type === 'traf')) {
      const tfhd = child(traf, 'tfhd');
      if (!tfhd) continue;
      const flags = u32(tfhd.start) & 0xffffff, track = tracks.get(u32(tfhd.start + 4));
      if (!track) continue;
      let at = tfhd.start + 8;
      if (flags & 0x1) at += 8;
      if (flags & 0x2) at += 4;
      const fallback = flags & 0x8 ? u32(at) : track.fallback;
      for (const trun of boxes(traf.start, traf.end).filter(box => box.type === 'trun')) {
        const runFlags = u32(trun.start) & 0xffffff, count = u32(trun.start + 4);
        let cursor = trun.start + 8 + (runFlags & 0x1 ? 4 : 0) + (runFlags & 0x4 ? 4 : 0);
        const fields = [0x100, 0x200, 0x400, 0x800].filter(flag => runFlags & flag).length;
        for (let sample = 0; sample < count && cursor + fields * 4 <= trun.end; sample += 1) {
          track.total += runFlags & 0x100 ? u32(cursor) : fallback;
          cursor += fields * 4;
        }
      }
    }
  }
  const seconds = Math.max(0, ...[...tracks.values()].filter(track => track.timescale).map(track => track.total / track.timescale));
  return seconds || null;
}

/** Validates one upload and returns its stored description. */
export function inspectUpload(bytes) {
  if (!bytes.length) fail('Choose a photo or video.');
  const ext = sniff(bytes);
  if (!ext) fail('Use a JPEG, PNG, WebP or GIF photo, or an MP4/MOV video. (HEIC photos: export them as JPEG first.)');
  const { type, mime } = TYPES[ext];
  if (type === 'photo' && bytes.length > PHOTO_LIMIT) fail('Photos can be at most 20 MB.');
  if (type === 'video' && bytes.length > VIDEO_LIMIT) fail('The video can be at most 300 MB.');
  let duration = null;
  if (type === 'video') {
    duration = videoDuration(bytes);
    if (duration === null) fail('Could not read the video’s length. Try exporting it as MP4.');
    if (duration > MAX_VIDEO_SECONDS + 0.5) fail('Videos can be at most two minutes long.');
    duration = Math.round(duration * 10) / 10;
  }
  return { ext, type, mime, bytes: bytes.length, duration };
}
