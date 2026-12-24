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
