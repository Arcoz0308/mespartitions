'use strict';

// Logique musicale pure : quelles notes d'une portée appartiennent à un pupitre.
// Aucun accès au DOM ni au moteur de gravure, pour pouvoir la tester avec Node.
//
// Une entrée décrit ce qu'une voix MusicXML écrit à un instant :
//   { voice, start, end, notes: [{ pitch, … }] }   — `notes` vide pour un silence.
const Voices = (() => {
  const DEFAULT_NAMES = {
    F: { 2: ['Ténor / Baryton', 'Basse'], 3: ['Ténor', 'Baryton', 'Basse'],
      4: ['Ténor 1', 'Ténor 2', 'Baryton', 'Basse'] },
    G: { 2: ['Soprano', 'Alto'], 3: ['Soprano', 'Mezzo', 'Alto'],
      4: ['Soprano 1', 'Soprano 2', 'Alto 1', 'Alto 2'] }
  };
  const SINGLE_VOICE = /^(sopran|mezzo|alt|contralt|t[ée]nor|bar[iy]t|bass)/i;

  const INSTRUMENT = new RegExp('^(piano|klavier|clavier|clavecin|cembalo|harpsichord|keyboard|synth|'
    + 'org(ue|an|el)|continuo|accomp|harp|guitar|viol|alto [àa] cordes|cello|'
    + 'contreba|double bass|fl[ûu]te|oboe|hautbois|clarinet|basson|bassoon|cor\\b|horn|tromp|trumpet|'
    + 'tromb|tuba|saxo|timpani|timbales|percu|drum|batterie|string|cordes|orchest)', 'i');

  /** Voix écrites de haut en bas ; à défaut de croisement net, l'ordre MusicXML. */
  function orderedVoices(entries) {
    const ids = [...new Set(entries.map(entry => entry.voice))];
    const tops = new Map(ids.map(id => [id, new Map()]));
    for (const entry of entries) {
      if (entry.notes.length) {
        tops.get(entry.voice).set(entry.start, Math.max(...entry.notes.map(note => note.pitch)));
      }
    }
    const balance = (a, b) => {
      let sum = 0;
      for (const [start, pitch] of tops.get(a)) {
        const other = tops.get(b).get(start);
        if (other !== undefined) sum += Math.sign(other - pitch);
      }
      return sum;
    };
    return ids.sort((a, b) => balance(a, b) || a - b);
  }

  /** Emplacements chantés ou tus à chaque attaque, du plus aigu au plus grave. */
  function slotsByOnset(entries) {
    const lanes = orderedVoices(entries).map(id => entries
      .filter(entry => entry.voice === id)
      .sort((a, b) => a.start - b.start));
    const cursors = lanes.map(() => 0);
    const onsets = [...new Set(entries.map(entry => entry.start))].sort((a, b) => a - b);

    return onsets.map(time => {
      const slots = [];
      lanes.forEach((lane, index) => {
        while (cursors[index] < lane.length && lane[cursors[index]].end <= time) cursors[index] += 1;
        const entry = lane[cursors[index]];
        if (!entry || entry.start > time) return;
        if (!entry.notes.length) {
          slots.push({ entry, note: null });
          return;
        }
        [...entry.notes].sort((a, b) => b.pitch - a.pitch).forEach(note => slots.push({ entry, note }));
      });
      return { time, slots };
    });
  }

  /**
   * Emplacement du pupitre `role` (0 = le plus aigu) parmi `available` notes.
   * Trois pupitres, deux notes : les deux du haut partagent la plus haute.
   */
  function slotIndex(role, roleCount, available) {
    if (available <= roleCount) return Math.floor(role * available / roleCount);
    return Math.round(role * (available - 1) / Math.max(1, roleCount - 1));
  }

  /** Nombre maximal de notes ou de silences superposés sur la portée. */
  function maximumSlots(entries) {
    return slotsByOnset(entries).reduce((most, { slots }) => Math.max(most, slots.length), 0);
  }

  /** Accompagnement, d'après le nom de la partie. */
  function isInstrument(partName) {
    return INSTRUMENT.test((partName || '').trim());
  }

  function roleNames(partName, clef, slotCount, isAccompaniment = false) {
    const name = (partName || '').trim();
    if (isAccompaniment) {
      return slotCount <= 1 ? [name] : Array.from({ length: slotCount }, (_, index) => `${name} ${index + 1}`);
    }
    const pieces = name.split(/\s*(?:[/,&+]|\bet\b|\band\b)\s*/i).filter(Boolean);
    if (pieces.length > 1 && pieces.length >= slotCount) return pieces;
    if (slotCount <= 1) return [name || 'Voix'];
    if (pieces.length === 1 && SINGLE_VOICE.test(name)) {
      return Array.from({ length: slotCount }, (_, index) => `${name} ${index + 1}`);
    }
    return DEFAULT_NAMES[clef === 'F' ? 'F' : 'G'][slotCount]
      || Array.from({ length: slotCount }, (_, index) => `${name || 'Voix'} ${index + 1}`);
  }

  /**
   * Ligne d'un pupitre : notes et silences dans l'ordre. `joined` indique que la
   * note prolonge la précédente sans silence, donc que le guide peut les relier.
   */
  function line(entries, role, roleCount) {
    const result = [];
    let previous = null;
    for (const { time, slots } of slotsByOnset(entries)) {
      const slot = slots.length ? slots[slotIndex(role, roleCount, slots.length)] : null;
      if (!slot) {
        previous = null;
        continue;
      }
      if (slot.entry.start !== time) continue;
      result.push({
        entry: slot.entry,
        note: slot.note,
        joined: Boolean(slot.note && previous && previous.end >= time)
      });
      previous = slot.note ? slot.entry : null;
    }
    return result;
  }

  /**
   * Notes à jouer, en secondes. `bars` décrit chaque mesure : { start, end, bpm },
   * où `whole` est la durée d'une ronde et `bpm` compte des noires.
   */
  function playback(lines, bars, whole) {
    let elapsed = 0;
    const timed = bars.map(bar => {
      const seconds = 240 / bar.bpm / whole;
      const from = elapsed;
      elapsed += (bar.end - bar.start) * seconds;
      return { ...bar, from, seconds };
    });
    const at = time => {
      const bar = timed.findLast(candidate => candidate.start <= time) ?? timed[0];
      return bar.from + (time - bar.start) * bar.seconds;
    };

    const notes = [];
    const played = new Set();
    for (const items of lines) {
      let last = null;
      items.forEach(({ entry, note }, index) => {
        if (!note) {
          last = null;
          return;
        }
        // La ligne peut passer à une autre note avant la fin de celle-ci.
        const next = items[index + 1]?.entry.start ?? Infinity;
        const end = Math.min(entry.end, next);
        if (note.tied && last?.pitch === note.pitch && last.end === entry.start) {
          last.end = end;
          return;
        }
        last = { pitch: note.pitch, start: entry.start, end };
        notes.push(last);
      });
    }
    return {
      // Deux pupitres à l'unisson ne font sonner la note qu'une fois.
      notes: notes.filter(({ pitch, start, end }) => {
        const key = `${pitch}/${start}/${end}`;
        return !played.has(key) && played.add(key);
      }).map(({ pitch, start, end }) => ({ pitch, start: at(start), duration: at(end) - at(start) })),
      starts: timed.map(bar => bar.from),
      duration: elapsed
    };
  }

  /** Encodage d'un document XML : sa marque d'ordre, sa forme, puis sa déclaration. */
  function xmlEncoding(bytes) {
    const [first, second] = bytes;
    if ((first === 0xFF && second === 0xFE) || (first === 0x3C && second === 0)) return 'utf-16le';
    if ((first === 0xFE && second === 0xFF) || (first === 0 && second === 0x3C)) return 'utf-16be';
    const start = String.fromCharCode(...bytes.slice(0, 200));
    const declared = /^(?:\xEF\xBB\xBF)?<\?xml[^>]*?encoding\s*=\s*["']([\w.:-]+)["']/.exec(start)?.[1];
    // Le texte vient d'être lu octet par octet : une déclaration UTF-16 serait fausse.
    return declared && !/^utf-?16/i.test(declared) ? declared : 'utf-8';
  }

  return { isInstrument, line, maximumSlots, playback, roleNames, slotIndex, xmlEncoding };
})();

if (typeof module !== 'undefined') module.exports = Voices;
