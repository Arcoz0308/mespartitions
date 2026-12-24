'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const Voices = require('../MesPartitions/Resources/Renderer/voices.js');

const at = (voice, start, end, ...pitches) => ({ voice, start, end, notes: pitches.map(pitch => ({ pitch })) });
const sung = (entries, role, count) => Voices.line(entries, role, count)
  .map(item => (item.note ? item.note.pitch : null));
const joins = (entries, role, count) => Voices.line(entries, role, count).map(item => item.joined);

test('règle ténor, baryton, basse sur une portée en accords', () => {
  const entries = [at(1, 0, 1, 53, 57, 60), at(1, 1, 2, 55, 62), at(1, 2, 3, 60)];
  assert.deepEqual(sung(entries, 0, 3), [60, 62, 60]);
  assert.deepEqual(sung(entries, 1, 3), [57, 62, 60]);
  assert.deepEqual(sung(entries, 2, 3), [53, 55, 60]);
});

test('même règle quand les pupitres sont écrits en voix séparées', () => {
  const entries = [at(1, 0, 1, 60), at(2, 0, 1, 57), at(3, 0, 1, 53), at(1, 1, 2, 57, 62), at(2, 1, 2, 50)];
  assert.deepEqual(sung(entries, 0, 3), [60, 62]);
  assert.deepEqual(sung(entries, 1, 3), [57, 57]);
  assert.deepEqual(sung(entries, 2, 3), [53, 50]);
});

test('rythmes indépendants : la note tenue n’emprunte pas celle du voisin', () => {
  const entries = [at(1, 0, 4, 67), at(2, 0, 2, 60), at(2, 2, 4, 62)];
  assert.deepEqual(sung(entries, 0, 2), [67]);
  assert.deepEqual(sung(entries, 1, 2), [60, 62]);
});

test('un silence écrit reste un silence, une voix absente devient un unisson', () => {
  const rest = [at(1, 0, 1), at(2, 0, 1, 50), at(1, 1, 2, 60), at(2, 1, 2, 50)];
  assert.deepEqual(sung(rest, 0, 2), [null, 60]);
  const unison = [at(1, 0, 1, 60), at(1, 1, 2, 62), at(2, 1, 2, 50)];
  assert.deepEqual(sung(unison, 1, 2), [60, 50]);
});

test('le guide s’interrompt aux silences et aux trous', () => {
  const entries = [at(1, 0, 1, 60), at(1, 1, 2, 62), at(1, 2, 3), at(1, 3, 4, 64), at(1, 5, 6, 65)];
  assert.deepEqual(joins(entries, 0, 1), [false, true, false, false, false]);
});

test('un croisement ponctuel ne change pas l’ordre des voix', () => {
  const entries = [at(1, 0, 1, 60), at(2, 0, 1, 55), at(1, 1, 2, 57), at(2, 1, 2, 59), at(1, 2, 3, 60), at(2, 2, 3, 55)];
  assert.deepEqual(sung(entries, 0, 2), [60, 57, 60]);
});

test('noms des pupitres', () => {
  assert.deepEqual(Voices.roleNames('Ténor / Basse', 'F', 2), ['Ténor', 'Basse']);
  assert.deepEqual(Voices.roleNames('Ténor / Basse', 'F', 3), ['Ténor', 'Baryton', 'Basse']);
  assert.deepEqual(Voices.roleNames('Hommes', 'F', 2), ['Ténor / Baryton', 'Basse']);
  assert.deepEqual(Voices.roleNames('Soprano', 'G', 2), ['Soprano 1', 'Soprano 2']);
  assert.deepEqual(Voices.roleNames('Alto', 'G', 1), ['Alto']);
});

test('un accompagnement ne prend pas le nom d’un pupitre', () => {
  for (const name of ['Piano', 'Orgue', 'Piano (portée 1)', 'Violoncello', 'Cor']) assert.ok(Voices.isInstrument(name), name);
  for (const name of ['Soprano', 'Alto', 'Chœur', 'Ténor / Basse', 'Coro', 'Voix', '']) assert.ok(!Voices.isInstrument(name), name);
  assert.deepEqual(Voices.roleNames('Piano (portée 1)', 'G', 2, true), ['Piano (portée 1) 1', 'Piano (portée 1) 2']);
});

test('encodage du document XML', () => {
  const encoding = text => Voices.xmlEncoding(Uint8Array.from(text, character => character.charCodeAt(0)));
  assert.equal(encoding('<?xml version="1.0" encoding="ISO-8859-1"?><a/>'), 'ISO-8859-1');
  assert.equal(encoding("<?xml version='1.0' encoding='UTF-8'?><a/>"), 'UTF-8');
  assert.equal(encoding('<?xml version="1.0"?><a encoding="ISO-8859-1"/>'), 'utf-8');
  assert.equal(encoding('<?xml version="1.0" encoding="UTF-16"?><a/>'), 'utf-8');
  assert.equal(encoding('\xFF\xFE<\0'), 'utf-16le');
  assert.equal(encoding('\0<\0?'), 'utf-16be');
});

test('écoute : tempo, liaisons et silences', () => {
  const tied = at(1, 4, 6, 60);
  tied.notes[0].tied = true;
  const line = Voices.line([at(1, 0, 2, 60), at(1, 2, 4, 60), tied, at(1, 6, 8), at(1, 8, 12, 64)], 0, 1);
  const bars = [{ start: 0, end: 4, bpm: 60 }, { start: 4, end: 8, bpm: 120 }, { start: 8, end: 12, bpm: 120 }];
  assert.deepEqual(Voices.playback([line], bars, 4), {
    notes: [
      { pitch: 60, start: 0, duration: 2 },
      { pitch: 60, start: 2, duration: 3 },
      { pitch: 64, start: 6, duration: 2 }
    ],
    starts: [0, 4, 6],
    duration: 8
  });
});

test('écoute : l’unisson de deux pupitres ne sonne qu’une fois', () => {
  const entries = [at(1, 0, 4, 60)];
  const lines = [Voices.line(entries, 0, 2), Voices.line(entries, 1, 2)];
  assert.equal(Voices.playback(lines, [{ start: 0, end: 4, bpm: 60 }], 4).notes.length, 1);
});
