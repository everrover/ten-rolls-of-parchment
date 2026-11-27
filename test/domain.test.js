import test from 'node:test';
import assert from 'node:assert/strict';
import { normalize, wordCount, fnv1a, dailyPrompt, PROMPTS, parseTags, addDays, currentStreak, longestStreak, writingLevel, excerpt, matchesSearch, heatmapWeeks, validDay, onThisDay, entryFileName, extractTags, charCount, kindOf, mergeLegacyText, mediaSummary } from '../lib/domain.js';

// These exact values are pinned in ios/ERsLogTests/DomainTests.swift too.
test('normalize and word counts', () => {
  assert.equal(normalize('  Ｍy   Journal '), 'my journal');
  assert.equal(wordCount("Don't stop — well-known 42 cafés!"), 5);
  assert.equal(wordCount(''), 0);
});
test('FNV-1a and the daily prompt are stable', () => {
  assert.equal(fnv1a(''), 0x811c9dc5);
  assert.equal(fnv1a('prompt:2026-11-27'), 1064510962);
  assert.equal(PROMPTS.length, 60);
  assert.equal(dailyPrompt('2026-11-27'), PROMPTS[1064510962 % 60]);
  assert.notEqual(dailyPrompt('2026-11-27', 1), dailyPrompt('2026-11-27'));
});
test('tags', () => {
  assert.deepEqual(parseTags('#Work, travel ,work,, Late  Night'), ['work', 'travel', 'late night']);
  assert.equal(parseTags(Array.from({ length: 20 }, (_, i) => `t${i}`)).length, 12);
});
test('days and streaks', () => {
  assert.equal(addDays('2026-02-28', 1), '2026-03-01');
  assert.equal(validDay('2026-02-30'), false);
  const days = { '2026-11-25': 10, '2026-11-26': 5, '2026-11-20': 1, '2026-11-21': 1, '2026-11-22': 1, '2026-11-23': 1 };
  assert.equal(currentStreak(days, '2026-11-27'), 2);   // yesterday still counts
  assert.equal(currentStreak({ ...days, '2026-11-27': 3 }, '2026-11-27'), 3);
  assert.equal(currentStreak(days, '2026-11-28'), 0);
  assert.equal(longestStreak({ ...days, '2026-11-24': 1 }), 7);
  assert.equal(onThisDay('2025-11-27', '2026-11-27'), true);
  assert.equal(onThisDay('2026-11-27', '2026-11-27'), false);
});
test('writing levels', () => {
  assert.deepEqual([0, 100, 125, 249, 250].map(words => writingLevel(words, 250)), ['none', 'some', 'partial', 'partial', 'all']);
  assert.equal(writingLevel(3, 0), 'all');
});
test('excerpt, search and file names', () => {
  assert.equal(excerpt('# Title\n\n**Bold** and [a link](https://x.y) here'), 'Title Bold and a link here');
  const entry = { body: 'Rainy walk. Met *Sam* at the café #walks', tags: ['walks'], prompt: null };
  assert.ok(matchesSearch(entry, 'sam café'));
  assert.ok(matchesSearch(entry, '#walks'));
  assert.ok(!matchesSearch(entry, '#walk'));
  assert.equal(entryFileName({ day: '2026-11-27', body: 'A Rainy Walk! and more' }), '2026-11-27-a-rainy-walk-and-more.md');
});
test('heatmap weeks start on Monday and stop today', () => {
  const weeks = heatmapWeeks('2026-11-27', 2); // a Friday
  assert.equal(weeks[0][0], '2026-11-16');
  assert.equal(weeks[1][4], '2026-11-27');
  assert.equal(weeks[1][5], null);
});

test('inline hashtags, kinds and legacy merging', () => {
  assert.deepEqual(extractTags('# Heading\nLovely #Walks and #late-night-tea, C# page/#x &#39; ##dup #walks #2026 #tag-'), ['walks', 'late-night-tea', '2026', 'tag']);
  assert.equal(charCount('héllo 👋🏽'), 8);
  assert.equal(kindOf('x'.repeat(319)), 'short');
  assert.equal(kindOf('x'.repeat(320)), 'long');
  assert.equal(kindOf('👋'.repeat(319)), 'short'); // code points, not UTF-16 units
  assert.equal(mergeLegacyText({ title: 'Trip', body: 'Saw the sea #travel', tags: ['travel', 'Late Night'] }), 'Trip\n\nSaw the sea #travel\n\n#late-night');
  assert.equal(mediaSummary([{ type: 'photo' }, { type: 'photo' }]), '2 photos');
  assert.equal(mediaSummary([{ type: 'video', duration: 44.6 }]), 'a 45-second video');
});

test('feed captions: Markdown removed, line breaks kept, cut near 320 code points at a word', async () => {
  const { caption } = await import('../lib/domain.js');
  assert.deepEqual(caption('# Hi\n\n**Bold** line  one\n\n\n\nnext #tag'), { text: 'Hi\n\nBold line one\n\nnext #tag', more: false });
  const long = caption('word '.repeat(80));
  assert.equal(long.more, true);
  assert.equal(long.text.length, 319);
  assert.ok(long.text.endsWith('word'));
  assert.equal(caption('x'.repeat(320)).more, false);
});
test('stats ranges: last seven days and Monday-first month weeks', async () => {
  const { lastDays, monthWeeks, addMonths } = await import('../lib/domain.js');
  assert.deepEqual(lastDays('2026-11-27'), ['2026-11-21', '2026-11-22', '2026-11-23', '2026-11-24', '2026-11-25', '2026-11-26', '2026-11-27']);
  const feb = monthWeeks('2026-02-10');
  assert.equal(feb.length, 5);
  assert.deepEqual(feb[0].slice(5), [null, '2026-02-01']);
  assert.equal(feb[4][6], null);
  assert.equal(monthWeeks('2026-11-27').length, 6);
  assert.equal(addMonths('2026-01-31', 1), '2026-02-01');
  assert.equal(addMonths('2026-01-15', -1), '2025-12-01');
});
