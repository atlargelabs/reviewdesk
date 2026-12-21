"""Compile a real sample and validate the portable PDF with Poppler, not PDFKit."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
ENGINE = os.environ.get('ENGINE', 'tectonic')
STYLE = ROOT / 'latex' / 'reviewdesk.sty'
SAMPLE = (ROOT / 'examples' / 'quickstart.tex').read_text(encoding='utf8')
LINK = 'https://github.com/atlargelabs/reviewdesk/blob/main/README.md#review-'


def compile_pdf(source, folder, valid=True):
    (folder / 'review.tex').write_text(source, encoding='utf8')
    if ENGINE == 'tectonic':
        cmd = ['tectonic', '--untrusted', '-Z', 'deterministic-mode']
        if os.environ.get('OFFLINE'):
            cmd.append('--only-cached')
    elif ENGINE in ('pdflatex', 'xelatex', 'lualatex'):
        cmd = [ENGINE, '-no-shell-escape', '-halt-on-error', '-interaction=nonstopmode']
    else:
        raise ValueError(ENGINE)
    run = subprocess.run(cmd + ['review.tex'], cwd=folder, stdout=subprocess.PIPE,
                         stderr=subprocess.STDOUT, timeout=90)
    if valid != (run.returncode == 0) or (not valid and b'ReviewDesk:' not in run.stdout):
        raise AssertionError(run.stdout.decode(errors='replace')[-2200:])
    return folder / 'review.pdf'


def inspect(path):
    def info(flag):
        return subprocess.check_output(['pdfinfo', flag, path], encoding='utf8')
    entries = dict((k, v.strip()) for k, v in (row.split(':', 1)
                   for row in info('-custom').splitlines() if ':' in row))
    assert entries['ReviewDeskV1'] == 'org.atlargelabs.reviewdesk-demo'
    urls = [line.split()[-1] for line in info('-url').splitlines() if LINK in line]
    assert urls == [LINK + 'DEMO-0' + str(i) for i in range(1, 4)], urls
    assert [entries[f'RD{i}ID'] for i in range(1, 4)] == ['DEMO-01', 'DEMO-02', 'DEMO-03']

    def read(key):
        size = int(entries[key])
        text = ''.join(entries[f'{key}x{j}'] for j in range(1, size + 1, 8000))
        assert len(text) == size and text == text.upper()
        return bytes.fromhex(text).decode('utf8')
    assert read('RD1Q') == 'How many minutes are in two hours?'
    assert read('RD1A') == r'Two hours contain $2\times 60=120$ minutes.'
    assert read('RD3A') == ''
    return [(read(f'RD{i}Q'), read(f'RD{i}A')) for i in range(1, 4)]


def main():
    expected = inspect(ROOT / 'examples' / 'quickstart.pdf')
    with tempfile.TemporaryDirectory() as name:
        folder = Path(name)
        shutil.copy(STYLE, folder)
        assert inspect(compile_pdf(SAMPLE, folder)) == expected
        # UTF-8 and a field spanning several PDF strings.
        text = 'Café ' * 1550 + 'done.'
        extended = SAMPLE.replace('The sum of two and two is five.', text)
        assert inspect(compile_pdf(extended, folder))[1][1] == text
        for invalid in (SAMPLE.replace('DEMO-03', 'DEMO-01'),
                        SAMPLE.replace('DEMO-03', 'bad-id'),
                        SAMPLE.replace('org.atlargelabs.reviewdesk-demo', '../bad'),
                        SAMPLE.replace('How many minutes are in two hours?', '')):
            compile_pdf(invalid, folder, valid=False)
    print(ENGINE + ': sample, links, Unicode chunks and invalid input tests passed.')


if __name__ == '__main__':
    main()
