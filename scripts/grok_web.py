"""Generate the Grok document-start script using only checked-in resources."""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
GROK = ROOT / 'shims/mobile/grok'


def compact(value):
    return json.dumps(value, separators=(',', ':'))


def helpers():
    # The adaptive path must use the same reviewed transformations as the pinned path.
    edits = {r['sid']: [e[2] for e in r['edits']] for r in json.loads((GROK / 'Rules.json').read_text())}

    def prefix(s, suffix):
        if not s.endswith(suffix):
            raise ValueError('Update Grok adaptive helper extraction')
        return s[:-len(suffix)]

    return dict(fences=prefix(edits[54][0], '(e,e=>(t.push(e),`<<CODE_BLOCK_${t.length-1}>>`))'),
                utf=prefix(edits[54][1], '(i.slice(0,r))'), dots=prefix(edits[82][0], '(a)'),
                ascii=edits[82][2], slash=edits[94][1], dollars=edits[94][0])


def page_script():
    text = (GROK / 'Compatibility.js').read_text()
    for token, file in [('/*RUNTIME*/', 'Runtime.js'), ('/*JOINERS*/', 'Joiners.js'),
                        ('/*ADAPTIVE*/', 'Adaptive.js'), ('/*CACHE*/', 'Cache.js'),
                        ('__JOIN_DATA__', 'Joiner.json'), ('__RULES__', 'Rules.json'),
                        ('__PATTERNS__', 'Patterns.json'), ('__HELPERS__', None),
                        ('/*ACORN*/', ROOT / 'third_party/acorn/parse.js')]:
        fragment = (GROK / file).read_text() if file else compact(helpers())
        if str(file).endswith('.json'):
            fragment = compact(json.loads(fragment))
        if text.count(token) != 1:
            raise ValueError('Invalid Grok script marker: ' + token)
        text = text.replace(token, fragment)
    if text.count('__GROK_SESSION__') != 1:
        raise ValueError('Incorrect cache marker')
    return text


def write_header(work):
    page = json.dumps(page_script(), ensure_ascii=False)
    (Path(work) / 'GrokPage.inc').write_text('static const char EncoreGrokPage[] = ' + page + ';\n')
