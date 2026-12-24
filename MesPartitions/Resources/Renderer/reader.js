'use strict';

const score = document.getElementById('score');
let display;

window.renderScore = async (base64, title) => {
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

  display?.dispose();
  score.replaceChildren();
  score.classList.remove('is-rendered');

  display = new opensheetmusicdisplay.OpenSheetMusicDisplay(score, {
    backend: 'svg',
    autoResize: false,
    pageFormat: 'A4_P',
    newSystemFromXML: true,
    newPageFromXML: true,
    disableCursor: true,
    keepWarm: false
  });
  await display.load(parsedScore, title);
  display.render();
  score.classList.add('is-rendered');
};
