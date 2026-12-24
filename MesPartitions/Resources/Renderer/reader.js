'use strict';

const SVG_NS = 'http://www.w3.org/2000/svg';
const TICKS = 20160; // par ronde : divisible par les triolets, quintolets et septolets
const PAGE_MARGIN = 5; // en interlignes ; 1 interligne = 10 dixièmes MusicXML = 10 px gravés
const DEFAULT_MUSIC_WIDTH = 1420; // portée de 4,8 mm sur 170 mm de musique
const DEFAULT_TEMPO = 90; // noires par minute, si la partition n'indique rien
const GUIDE_GAP = 4; // espace laissé entre une tête de note et le guide

const score = document.getElementById('score');
let display;
let staves = [];
let measures = [];
let marks = [];

/** Grave la partition et affiche la page demandée. */
window.renderScore = async (base64, title, page) => {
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
  measures = indexMeasures();
  drawMeasureNumbers();
  const layout = window.updateLayout();
  const target = Math.min(page, layout.pages.length - 1);
  window.scrollTo(Math.floor(target / layout.columns) * window.innerWidth, 0);
  return {
    voices: singableStaves().flatMap(staff => staff.roles.map(({ id, name }) => ({ id, name }))),
    measures: measures.map(({ number, hidden, page }) => ({ number, hidden, page })),
    layout
  };
};

/** Pupitres proposés au choix : l'accompagnement n'y figure que s'il est seul. */
function singableStaves() {
  const sung = staves.filter(staff => !staff.isInstrument);
  return sung.length ? sung : staves;
}

window.showMeasureNumbers = isOn => {
  score.classList.toggle('shows-numbers', isOn);
};

/** Pose les repères au-dessus de leur mesure. `list` : { id, measure, text, isLink }. */
window.showMarks = list => {
  score.querySelectorAll('.mark').forEach(element => element.remove());
  marks = [];
  for (const mark of list) {
    const measure = measures[mark.measure];
    if (measure) marks.push({ id: mark.id, page: measure.page, frame: drawMark(mark, measure) });
  }
};

/** Repère ou mesure sous un point de la page web. */
window.itemAt = (x, y) => {
  const sheets = pages();
  const page = sheets.findIndex(svg => contains(documentFrame(svg), x, y));
  if (page < 0) return null;
  const frame = documentFrame(sheets[page]);
  const scale = sheets[page].viewBox.baseVal.width / frame.width;
  const [left, top] = [(x - frame.x) * scale, (y - frame.y) * scale];
  const mark = marks.find(item => item.page === page && contains(item.frame, left, top, 12));
  if (mark) return { mark: mark.id };
  const measure = measures.findIndex(item => item.page === page && contains(
    { x: item.x, y: item.top, width: item.width, height: item.bottom - item.top }, left, top, 0, 30));
  return measure < 0 ? null : { measure };
};

/** Souligne brièvement une mesure et renvoie son cadre dans la page web. */
window.revealMeasure = index => {
  const measure = measures[index];
  if (!measure) return null;
  score.querySelectorAll('.measure-flash').forEach(element => element.remove());
  const flash = measureFrame(measure, 'measure-flash');
  flash.addEventListener('animationend', () => flash.remove());
  measure.svg.prepend(flash);
  return documentFrame(flash);
};

/** Notes d'une voix et début des mesures, en secondes. `id` nul : toutes les voix. */
window.playback = id => {
  const chosen = staves.flatMap(staff => staff.roles.map((role, index) => ({ staff, role, index })))
    .filter(item => id === null || item.role.id === id);
  const sheet = display.Sheet;
  const bars = sheet.SourceMeasures.map(measure => ({
    start: Math.round(measure.AbsoluteTimestamp.RealValue * TICKS),
    end: Math.round((measure.AbsoluteTimestamp.RealValue + measure.Duration.RealValue) * TICKS),
    bpm: (sheet.HasBPMInfo && measure.TempoInBPM) || DEFAULT_TEMPO
  }));
  const lines = chosen.map(({ staff, index }) => Voices.line(staff.entries, index, staff.roles.length));
  const { notes, starts, duration } = Voices.playback(lines, bars, TICKS);
  return {
    notes: notes.map(note => ({ ...note, pitch: note.pitch + 12 })), // OSMD place le do du milieu à 48
    measures: measures.map(measure => starts[measure.source]),
    duration
  };
};

/** Teinte la mesure en cours d'écoute. `index` nul : aucune. */
window.showPlaying = index => {
  score.querySelectorAll('.measure-playing').forEach(element => element.remove());
  const measure = measures[index];
  if (measure) measure.svg.prepend(measureFrame(measure, 'measure-playing'));
};

/**
 * Choisit une ou deux pages par écran et renvoie leur position.
 * Transmis à Swift à chaque changement de taille de l'écran.
 */
window.updateLayout = () => {
  const sheets = pages();
  const isSpread = sheets.length > 1 && window.matchMedia('(min-aspect-ratio: 4/3)').matches;
  score.classList.toggle('is-spread', isSpread);
  return { columns: isSpread ? 2 : 1, pages: sheets.map(documentFrame) };
};

new ResizeObserver(() => {
  if (score.classList.contains('is-rendered')) {
    window.webkit?.messageHandlers?.layout?.postMessage(window.updateLayout());
  }
}).observe(document.documentElement);

/** Met une voix en avant. `id` nul : toutes les voix redeviennent noires. */
window.selectVoice = (id, guide) => {
  score.querySelectorAll('.voice-guide').forEach(element => element.remove());
  score.querySelectorAll('.is-other, .has-words').forEach(element => {
    element.classList.remove('is-other', 'has-words');
  });
  const staff = singableStaves().find(candidate => candidate.roles.some(role => role.id === id));
  if (!staff) return;

  const role = staff.roles.findIndex(candidate => candidate.id === id);
  const line = Voices.line(staff.entries, role, staff.roles.length);
  dimOtherStaves(staff);
  dimOtherNotes(staff, line);
  if (guide !== 'none') drawGuide(line, guide === 'color');
};

function parse(base64) {
  const bytes = Uint8Array.from(atob(base64), character => character.charCodeAt(0));
  const xml = new TextDecoder(Voices.xmlEncoding(bytes), { fatal: true }).decode(bytes);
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

  return described.map(({ name, clef, hasWords }, staffIndex) => {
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
    const isInstrument = !hasWords && Voices.isInstrument(name);
    const names = Voices.roleNames(name, clef, Voices.maximumSlots(entries), isInstrument);
    const roles = names.map((roleName, role) => ({ id: `${staffIndex}:${role}/${names.length}`, name: roleName }));
    return { entries, lines, roles, isInstrument };
  }).filter(staff => staff.entries.some(entry => entry.notes.length));
}

function describeStaves(parsedScore) {
  const names = new Map([...parsedScore.querySelectorAll('part-list > score-part')]
    .map(part => [part.id, part.querySelector('part-name')?.textContent.trim() ?? '']));

  return [...parsedScore.querySelectorAll('score-partwise > part')].flatMap(part => {
    const count = Math.max(1, ...[...part.querySelectorAll('attributes > staves')]
      .map(element => parseInt(element.textContent, 10) || 1));
    const hasWords = part.querySelector('lyric') !== null;
    return Array.from({ length: count }, (_, index) => {
      const clef = [...part.querySelectorAll('attributes > clef')]
        .find(element => (element.getAttribute('number') ?? '1') === String(index + 1));
      const name = names.get(part.id) || 'Voix';
      return {
        name: count > 1 ? `${name} (portée ${index + 1})` : name,
        clef: clef?.querySelector('sign')?.textContent.trim() ?? 'G',
        hasWords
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
      .map(note => ({
        pitch: note.sourceNote.halfTone,
        tied: Boolean(note.sourceNote.NoteTie) && note.sourceNote.NoteTie.StartNote !== note.sourceNote,
        graphical: note
      })),
    graphicalNotes,
    lyrics: staffEntry.LyricsEntries
      .filter(lyric => lyric.LyricsEntry.Parent === source)
      .map(lyric => lyric.GraphicalLabel?.SVGNode)
      .filter(Boolean),
    system: measure.ParentMusicSystem
  };
}

// MARK: Mesures

function pages() {
  return [...score.querySelectorAll(':scope > div > svg')];
}

/**
 * Une mesure est désignée par sa position : deux mesures peuvent porter le même numéro.
 * `hidden` contient les numéros des silences regroupés dans la mesure dessinée.
 */
function indexMeasures() {
  const sheets = pages();
  const drawn = [];
  display.GraphicSheet.MeasureList.forEach((row, source) => {
    const staves = row.filter(measure => measure?.ParentStaffLine && measure.getSVGGElement?.());
    if (!staves.length) {
      drawn.at(-1)?.hidden.push(String(display.Sheet.SourceMeasures[source].getPrintedMeasureNumber()));
      return;
    }
    const first = staves[0];
    const box = first.PositionAndShape;
    const svg = first.getSVGGElement().ownerSVGElement;
    drawn.push({
      source,
      number: String(first.parentSourceMeasure.getPrintedMeasureNumber()),
      hidden: [],
      page: sheets.indexOf(svg),
      svg,
      staffLine: first.ParentStaffLine,
      x: box.AbsolutePosition.x * 10,
      width: box.Size.width * 10,
      top: box.AbsolutePosition.y * 10,
      bottom: staves.at(-1).PositionAndShape.AbsolutePosition.y * 10 + 40
    });
  });
  return drawn;
}

function measureFrame(measure, name) {
  return svgElement('rect', {
    class: name,
    x: measure.x - 4,
    y: measure.top - 14,
    width: measure.width + 8,
    height: measure.bottom - measure.top + 28,
    rx: 10
  });
}

/** Bord supérieur de la musique entre deux abscisses, pour poser un texte au-dessus. */
function skyline(measure, left, right) {
  const line = measure.staffLine;
  const origin = line.PositionAndShape.AbsolutePosition.x;
  const width = line.PositionAndShape.Size.width;
  const from = Math.max(0, left / 10 - origin);
  const to = Math.min(width, right / 10 - origin);
  const sky = line.SkyBottomLineCalculator.getSkyLineMinInRange(from, Math.max(from, to));
  return measure.top + Math.min(0, Number.isFinite(sky) ? sky : 0) * 10;
}

function drawMeasureNumbers() {
  for (const measure of measures) {
    const right = measure.x + 10 * measure.number.length;
    const top = skyline(measure, measure.x, right);
    const label = svgElement('text', {
      class: 'measure-number',
      x: measure.x,
      // Au début du morceau, le tempo occupe la place : le numéro reste contre la portée.
      y: (measure === measures[0] ? Math.max(top, measure.top - 25) : top) - 5
    });
    label.textContent = measure.number;
    measure.svg.append(label);
    const baseline = Number(label.getAttribute('y'));
    measure.numberFrame = { x: measure.x, y: baseline - 14, width: right - measure.x, height: 16 };
  }
}

function drawMark({ text, isLink }, measure) {
  const group = svgElement('g', { class: isLink ? 'mark is-link' : 'mark' });
  const shape = svgElement('rect', { rx: 7 });
  const label = svgElement('text', {});
  const title = text.replace(/\s+/g, ' ').trim();
  label.textContent = (title.length > 40 ? `${title.slice(0, 39)}…` : title) + (isLink ? ' →' : '');
  group.append(shape, label);
  measure.svg.append(group);

  const width = label.getComputedTextLength() + 16;
  const height = 26;
  const pageWidth = measure.svg.viewBox.baseVal.width;
  const x = Math.max(10, Math.min(measure.numberFrame.x + measure.numberFrame.width + 6, pageWidth - width - 10));
  const frame = { x, y: skyline(measure, x, x + width) - height - 4, width, height };
  // Un repère se place au-dessus des numéros et des autres repères, sans les couvrir.
  const obstacles = [
    ...measures.filter(item => item.page === measure.page).map(item => item.numberFrame),
    ...marks.filter(item => item.page === measure.page).map(item => item.frame)
  ].sort((a, b) => b.y - a.y);
  for (const obstacle of obstacles) {
    if (overlaps(frame, obstacle)) frame.y = obstacle.y - height - 2;
  }
  frame.y = Math.max(2, frame.y);

  for (const [key, value] of Object.entries(frame)) shape.setAttribute(key, value);
  label.setAttribute('x', frame.x + 8);
  label.setAttribute('y', frame.y + 19);
  return frame;
}

function overlaps(a, b) {
  return a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height;
}

function contains(frame, x, y, padX = 0, padY = padX) {
  return x >= frame.x - padX && x <= frame.x + frame.width + padX
    && y >= frame.y - padY && y <= frame.y + frame.height + padY;
}

function svgElement(name, attributes) {
  const element = document.createElementNS(SVG_NS, name);
  for (const [key, value] of Object.entries(attributes)) element.setAttribute(key, value);
  return element;
}

function documentFrame(element) {
  const box = element.getBoundingClientRect();
  return { x: box.x + window.scrollX, y: box.y + window.scrollY, width: box.width, height: box.height };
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

  const segment = svgElement('line', { class: 'voice-guide', x1: start.x, y1: start.y, x2: end.x, y2: end.y });
  if (isColored && to.pitch > from.pitch) segment.classList.add('is-rising');
  if (isColored && to.pitch < from.pitch) segment.classList.add('is-falling');
  from.svg.prepend(segment);
}
