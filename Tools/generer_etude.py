#!/usr/bin/env python3
"""Écrit EtudePupitres.musicxml, une page originale (CC0) qui sert de gabarit.

Quatre portées, onze mesures sur quatre systèmes, triolets, accords chiffrés et
une syllabe par note : la densité d'une page de chœur A4 courante.
"""
import sys

DIV = 6  # divisions par noire
CHORDS = ["C", "Am", "F", "G", "C", "Am", "Dm", "G", "Am", "F", "G"]
TRIADS = {"C": "CEG", "Am": "ACE", "F": "FAC", "G": "GBD", "Dm": "DFA"}
BREAKS = {3, 6, 9}
# (nom, clef, ligne, octaviation, note la plus basse)
STAVES = [
    ("Soprano", "G", 2, 0, ("E", 4)),
    ("Alto", "G", 2, 0, ("B", 3)),
    ("Ténor", "G", 2, -1, ("E", 3)),
    ("Basse", "F", 4, 0, ("F", 2)),
]
MELODY = "CDEFGFEDCDEGFEDCEDGFEDC"
WORDS = "le soir des cend sur la ri vière et nos voix sui vent son cours".split()
STEPS = "CDEFGAB"


def at_or_above(step, floor):
    f_step, f_oct = floor
    return step, f_oct + (STEPS.index(step) < STEPS.index(f_step))


def note(pitch, dur, kind, lyric=None, tup=None, beam=None, dot=False):
    out = ["<note>"]
    out.append("<rest/>" if pitch is None else f"<pitch><step>{pitch[0]}</step><octave>{pitch[1]}</octave></pitch>")
    out.append(f"<duration>{dur}</duration><voice>1</voice><type>{kind}</type>{'<dot/>' if dot else ''}")
    if tup is not None:
        out.append("<time-modification><actual-notes>3</actual-notes><normal-notes>2</normal-notes></time-modification>")
    if beam:
        out.append(f'<beam number="1">{beam}</beam>')
    if tup:
        out.append(f'<notations><tuplet type="{tup}" bracket="yes"/></notations>')
    if lyric:
        out.append(f'<lyric number="1"><syllabic>single</syllabic><text>{lyric}</text></lyric>')
    return "".join(out) + "</note>"


def triplets(pitches, words):
    """Demi-soupir + deux croches, puis trois croches, en triolets."""
    return "".join([
        note(None, 2, "eighth", tup="start"),
        note(pitches[0], 2, "eighth", words[0], "", "begin"),
        note(pitches[1], 2, "eighth", words[1], "stop", "end"),
        note(pitches[2], 2, "eighth", words[2], "start", "begin"),
        note(pitches[3], 2, "eighth", words[3], "", "continue"),
        note(pitches[4], 2, "eighth", words[4], "stop", "end"),
    ])


def measure(staff, m):
    chord = TRIADS[CHORDS[m]]
    floor = STAVES[staff][4]
    if staff == 1:  # la mélodie répond au motif
        tune = [at_or_above(MELODY[(m * 5 + i) % len(MELODY)], floor) for i in range(6)]
        words = [WORDS[(m * 6 + i) % len(WORDS)] for i in range(6)]
        return note(tune[0], 12, "half", words[0]) + triplets(tune[1:], words[1:])
    if staff == 3:
        root, fifth = at_or_above(chord[0], floor), at_or_above(chord[2], floor)
        return (note(root, 12, "half", "dam") + note(fifth, 6, "quarter", "da") + note(root, 6, "quarter", "dam"))
    tone = at_or_above(chord[1 if staff == 0 else 0], floor)
    if m == 8 and staff == 0:  # silence franc : le guide doit s'interrompre
        return note(None, 12, "half") + note(tone, 12, "half", "dam")
    return triplets([tone] * 5, ["dam"] * 5) + note(tone, 12, "half", "dam")


def harmony(name):
    kind = "minor" if name.endswith("m") else "major"
    return f"<harmony><root><root-step>{name[0]}</root-step></root><kind>{kind}</kind></harmony>"


def main(path):
    x = ['<?xml version="1.0" encoding="UTF-8"?>\n<score-partwise version="4.0">',
         "<work><work-title>Étude de pupitres</work-title></work>",
         '<identification><creator type="composer">Mes Partitions</creator>'
         "<rights>CC0 1.0</rights></identification>",
         "<defaults><scaling><millimeters>4.8</millimeters><tenths>40</tenths></scaling>"
         "<page-layout><page-height>2475</page-height><page-width>1750</page-width>"
         '<page-margins type="both"><left-margin>166</left-margin><right-margin>166</right-margin>'
         "<top-margin>170</top-margin><bottom-margin>170</bottom-margin></page-margins></page-layout></defaults>",
         "<part-list>"]
    for i, s in enumerate(STAVES, 1):
        x.append(f'<score-part id="P{i}"><part-name>{s[0]}</part-name></score-part>')
    x.append("</part-list>")
    for i, (_, sign, line, octave, _) in enumerate(STAVES):
        x.append(f'<part id="P{i + 1}">')
        for m in range(len(CHORDS)):
            x.append(f'<measure number="{m + 1}">')
            if m in BREAKS:
                x.append('<print new-system="yes"/>')
            if m == 0:
                change = f"<clef-octave-change>{octave}</clef-octave-change>" if octave else ""
                x.append(f"<attributes><divisions>{DIV}</divisions><key><fifths>0</fifths></key><time><beats>4</beats>"
                         f"<beat-type>4</beat-type></time><clef><sign>{sign}</sign><line>{line}</line>{change}</clef></attributes>")
            if i == 0:
                x.append(harmony(CHORDS[m]))
            x.append(measure(i, m))
            if m == len(CHORDS) - 1:
                x.append('<barline location="right"><bar-style>light-heavy</bar-style></barline>')
            x.append("</measure>")
        x.append("</part>")
    x.append("</score-partwise>")
    open(path, "w", encoding="utf-8").write("\n".join(x) + "\n")


main(sys.argv[1])
