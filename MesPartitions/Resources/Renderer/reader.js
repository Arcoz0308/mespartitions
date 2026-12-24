'use strict';

const SVG_NS = 'http://www.w3.org/2000/svg';
const TICKS = 20160; // par ronde : divisible par les triolets, quintolets et septolets
const PAGE_MARGIN = 5; // en interlignes ; 1 interligne = 10 dixièmes MusicXML = 10 px gravés
const DEFAULT_MUSIC_WIDTH = 1420; // portée de 4,8 mm sur 170 mm de musique
const GUIDE_GAP = 4; // espace laissé entre une tête de note et le guide

const score = document.getElementById('score');
let display;
let staves = [];

window.renderScore = async (base64, title) => {
  const parsedScore = parse(base64);

  display?.dispose();
  score.replaceChildren();
  score.classList.remove('is-rendered');
  score.style.setProperty('--engraving-width', `${engravingWidth(parsedScore)}px`);

  display = new opensheetmusicdisplay.OpenSheetMusicDisplay(score, {
    backend: 'svg',
    autoResize: false,
    pageFormat: 'A4_P',
    newSystemFromXML: true,
    newPageFromXML: true,
    disableCursor: true,
    keepWarm: false,
    drawPartNames: false
  });
  applyEngravingRules(display.EngravingRules);
  await display.load(parsedScore, title);
  display.render();
  score.classList.add('is-rendered');

  staves = indexStaves(parsedScore);
  return staves.flatMap(staff => staff.roles.map(({ id, name }) => ({ id, name })));
};

/** Met une voix en avant. `id` nul : toutes les voix redeviennent noires. */
window.selectVoice = (id, guide) => {
  score.querySelectorAll('.voice-guide').forEach(element => element.remove());
  score.querySelectorAll('.is-other, .has-words').forEach(element => {
    element.classList.remove('is-other', 'has-words');
  });
  const staff = staves.find(candidate => candidate.roles.some(role => role.id === id));
  if (!staff) return;

  const role = staff.roles.findIndex(candidate => candidate.id === id);
  const line = Voices.line(staff.entries, role, staff.roles.length);
  dimOtherStaves(staff);
  dimOtherNotes(staff, line);
  if (guide !== 'none') drawGuide(line, guide === 'color');
};

function parse(base64) {
  const bytes = Uint8Array.from(atob(base64), character => character.charCodeAt(0));
  let encoding = 'utf-8';
  if (bytes[0] === 0xFF && bytes[1] === 0xFE) {
    encoding = 'utf-16le';
  } else if (bytes[0] === 0xFE && bytes[1] === 0xFF) {
    encoding = 'utf-16be';
  }
  const xml = new TextDecoder(encoding, { fatal: true }).decode(bytes);
  const parsedScore = new DOMParser().parseFromString(xml, 'application/xml');

  if (parsedScore.documentElement.localName !== 'score-partwise'
      || parsedScore.getElementsByTagName('parsererror').length > 0) {
    throw new Error('Le contenu MusicXML est invalide.');
  }
  return parsedScore;
}

// MARK: Mise en page

/**
 * Garde la taille de portée de l'édition, mais remplace ses marges d'imprimante par
 * une marge fine : la musique occupe sur l'iPad la même place que sur la feuille A4.
 */
function engravingWidth(parsedScore) {
  const layout = parsedScore.querySelector('defaults > page-layout');
  const number = selector => parseFloat(layout?.querySelector(selector)?.textContent);
  const page = number('page-width');
  let music = DEFAULT_MUSIC_WIDTH;
  if (page > 0) {
    const left = number('left-margin');
    const right = number('right-margin');
    music = page - (left >= 0 ? left : page * 0.08) - (right >= 0 ? right : page * 0.08);
  }
  return Math.round(Math.min(1700, Math.max(800, music)) + 2 * PAGE_MARGIN * 10);
}

function applyEngravingRules(rules) {
  rules.PageLeftMargin = PAGE_MARGIN;
  rules.PageRightMargin = PAGE_MARGIN;
  rules.PageTopMargin = 4;
  rules.PageBottomMargin = 3;
  rules.TitleTopDistance = 1;
  rules.RenderMeasureNumbersOnlyAtSystemStart = true;
  rules.TupletNumberLimitConsecutiveRepetitions = false;
}

// MARK: Index des portées

function indexStaves(parsedScore) {
  const described = describeStaves(parsedScore);
  const measures = display.GraphicSheet.MeasureList;

  return described.map(({ name, clef }, staffIndex) => {
    const entries = [];
    const lines = new Set();
    for (const row of measures) {
      const measure = row[staffIndex];
      if (!measure) continue;
      const staffLine = measure.getSVGGElement?.()?.closest('.osmd-staffline');
      if (staffLine) lines.add(staffLine);
      for (const staffEntry of measure.staffEntries) {
        for (const voiceEntry of staffEntry.graphicalVoiceEntries) {
          const entry = readEntry(voiceEntry, staffEntry, measure);
          if (entry) entries.push(entry);
        }
      }
    }
    const names = Voices.roleNames(name, clef, Voices.maximumSlots(entries));
    const roles = names.map((roleName, role) => ({ id: `${staffIndex}:${role}/${names.length}`, name: roleName }));
    return { entries, lines, roles };
  }).filter(staff => staff.entries.some(entry => entry.notes.length));
}

function describeStaves(parsedScore) {
  const names = new Map([...parsedScore.querySelectorAll('part-list > score-part')]
    .map(part => [part.id, part.querySelector('part-name')?.textContent.trim() ?? '']));

  return [...parsedScore.querySelectorAll('score-partwise > part')].flatMap(part => {
    const count = Math.max(1, ...[...part.querySelectorAll('attributes > staves')]
      .map(element => parseInt(element.textContent, 10) || 1));
    return Array.from({ length: count }, (_, index) => {
      const clef = [...part.querySelectorAll('attributes > clef')]
        .find(element => (element.getAttribute('number') ?? '1') === String(index + 1));
      const name = names.get(part.id) || 'Voix';
      return {
        name: count > 1 ? `${name} (portée ${index + 1})` : name,
        clef: clef?.querySelector('sign')?.textContent.trim() ?? 'G'
      };
    });
  });
}

function readEntry(voiceEntry, staffEntry, measure) {
  const source = voiceEntry.parentVoiceEntry;
  const graphicalNotes = voiceEntry.notes.filter(note => note.sourceNote.PrintObject);
  if (source.IsGrace || !graphicalNotes.length) return null;

  const first = graphicalNotes[0].sourceNote;
  const start = Math.round(first.getAbsoluteTimestamp().RealValue * TICKS);
  const length = Math.max(...graphicalNotes.map(note => note.sourceNote.Length.RealValue));
  return {
    voice: source.ParentVoice.VoiceId,
    start,
    end: start + Math.round(length * TICKS),
    notes: graphicalNotes
      .filter(note => !note.sourceNote.isRest())
      .map(note => ({ pitch: note.sourceNote.halfTone, graphical: note })),
    graphicalNotes,
    lyrics: staffEntry.LyricsEntries
      .filter(lyric => lyric.LyricsEntry.Parent === source)
      .map(lyric => lyric.GraphicalLabel?.SVGNode)
      .filter(Boolean),
    system: measure.ParentMusicSystem
  };
}

// MARK: Mise en avant

function dimOtherStaves(selected) {
  score.querySelectorAll('.osmd-staffline').forEach(line => {
    if (!selected.lines.has(line)) line.classList.add('is-other');
  });
  // Sans paroles sous la portée choisie, celles de la portée la plus proche restent nettes.
  const hasWords = line => line.querySelector('.osmd-lyrics') !== null;
  for (const line of selected.lines) {
    if (hasWords(line)) continue;
    const system = [...line.ownerSVGElement.querySelectorAll('.osmd-staffline')]
      .filter(candidate => systemOf(candidate) === systemOf(line));
    const position = system.indexOf(line);
    const nearest = system.filter(hasWords)
      .sort((a, b) => Math.abs(system.indexOf(a) - position) - Math.abs(system.indexOf(b) - position))[0];
    nearest?.classList.add('has-words');
  }
  score.querySelectorAll('.osmd-staffline.is-other:not(.has-words)').forEach(line => {
    lyricLinks(line).forEach(link => link.classList.add('is-other'));
  });
}

/** Tirets et prolongements de syllabes : OSMD les dessine juste après leur portée. */
function lyricLinks(line) {
  const links = [];
  for (let next = line.nextElementSibling; next?.matches('.osmd-dash, .osmd-extender'); next = next.nextElementSibling) {
    links.push(next);
  }
  return links;
}

/** Les portées d'un système partagent la même première mesure (`osmd-m<mesure>-<portée>`). */
function systemOf(line) {
  return line.querySelector('.vf-measure')?.id.split('-')[1];
}

function dimOtherNotes(staff, line) {
  const chosen = new Set(line.filter(item => item.note).map(item => item.note.graphical));
  const chosenEntries = new Set(line.map(item => item.entry));
  const chosenSources = new Set([...chosen].map(note => note.sourceNote));
  const wordsAt = new Set(line.filter(item => item.entry.lyrics.length).map(item => item.entry.start));
  const dim = element => element?.classList.add('is-other');

  for (const entry of staff.entries) {
    if (!chosenEntries.has(entry)) {
      for (const note of entry.graphicalNotes) {
        dim(note.getSVGGElement());
        dim(note.getStemSVG());
        note.getLedgerLineSVGs().forEach(dim);
        note.getTieSVGs().forEach(dim);
        note.getSlurSVGs().forEach(dim);
      }
      if (wordsAt.has(entry.start)) entry.lyrics.forEach(dim);
    } else {
      for (const { graphical } of entry.notes) {
        if (!chosen.has(graphical)) dim(noteHead(graphical));
      }
    }
    for (const { graphical } of entry.notes) {
      const beamed = graphical.sourceNote.NoteBeam?.Notes ?? [];
      const beamIsOther = !beamed.some(note => chosenSources.has(note)) && !chosenEntries.has(entry);
      if (beamIsOther) graphical.getBeamSVGs().forEach(dim);
    }
  }
}

function noteHead(graphical) {
  const heads = graphical.getNoteheadSVGs();
  return heads[graphical.vfnoteIndex] ?? heads[0];
}

// MARK: Guide

/** Un trait par intervalle entre deux notes chantées à la suite, coloré selon le sens si demandé. */
function drawGuide(line, isColored) {
  let previous = null;
  for (const item of line) {
    const head = item.note && noteHead(item.note.graphical);
    if (!head) {
      previous = null;
      continue;
    }
    const box = head.getBBox();
    const point = {
      svg: head.ownerSVGElement,
      system: item.entry.system,
      pitch: item.note.pitch,
      x: box.x + box.width / 2,
      y: box.y + box.height / 2,
      clearance: box.width / 2 + GUIDE_GAP
    };
    if (item.joined && previous?.system === point.system) appendGuide(previous, point, isColored);
    previous = point;
  }
}

/** Le trait s'arrête avant chaque tête, pour ne jamais passer dessous. */
function appendGuide(from, to, isColored) {
  const length = Math.hypot(to.x - from.x, to.y - from.y);
  if (length <= from.clearance + to.clearance) return;
  const along = distance => ({
    x: from.x + (to.x - from.x) * distance / length,
    y: from.y + (to.y - from.y) * distance / length
  });
  const start = along(from.clearance);
  const end = along(length - to.clearance);

  const segment = document.createElementNS(SVG_NS, 'line');
  segment.classList.add('voice-guide');
  if (isColored && to.pitch > from.pitch) segment.classList.add('is-rising');
  if (isColored && to.pitch < from.pitch) segment.classList.add('is-falling');
  segment.setAttribute('x1', start.x);
  segment.setAttribute('y1', start.y);
  segment.setAttribute('x2', end.x);
  segment.setAttribute('y2', end.y);
  from.svg.prepend(segment);
}
