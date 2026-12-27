"""Offline handbook checks. Run with Python 3.9 or newer."""
import re,csv,sys
from pathlib import Path
root=Path(__file__).resolve().parents[1]
d=root/'docs/migration'
errors=[]
def check(ok,why):
    if not ok: errors.append(str(why))
for name in 'BASELINES ARCHITECTURE FEATURE-MATRIX SOURCE-MAP ISOLATION RUNTIME GRAPHICS PERFORMANCE COMPATIBILITY SECURITY-LICENSING TESTING UPSTREAM RELEASE ROADMAP TASKS CURRENT-STATE README'.split():
    check((d/(name+'.md')).is_file(),name)
roles=list((root/'agents').glob('*.md'))
skills=list((root/'.agents/skills').glob('*/SKILL.md'))
check(len(roles)>=11,'role cards')
check(len(skills)>=12,'skills')
routing=(root/'agents/README.md').read_text(encoding='utf-8')
for f in skills:
    check(f'name: {f.parent.name}\n' in f.read_text(encoding='utf-8'),f)
    check(f.parent.name+'/SKILL.md' in routing,'missing route '+f.parent.name)
for f in list(d.rglob('*.md'))+roles+skills+[root/'AGENTS.md']:
    raw=re.sub(r'```.*?```','',f.read_text(encoding='utf-8'),flags=re.S)
    for link in re.findall(r'\]\(([^ )]+)',raw):
        if link.startswith(('https:','http:','#','mailto:')): continue
        dest=(f.parent/link.split('#')[0]).resolve()
        check(root in dest.parents and dest.exists(),f'{f.name} missing {link}')
ids=[]
for line in (d/'TASKS.md').read_text(encoding='utf-8').splitlines():
    if line.startswith('## TS-'):
        id_=line.split()[1]
        check(id_ not in ids,'duplicate '+id_)
        ids.append(id_)
    if line.startswith('Requires '):
        for dep in re.findall('TS-[0-9]+',line):
            check(dep in ids[:-1],'invalid or forward dependency '+dep)
check(len(ids)>=17,'missing tasks')
with (d/'TEST-MAP.csv').open(encoding='utf-8',newline='') as fp:
    rows=list(csv.DictReader(fp))
check(len(rows)==105 and len({(r['donor_file'],r['line']) for r in rows})==105,'test map')
for r in rows:
    check(r['suggested_task'] in ids,r['function'])
    check((root/'Tests/WoWSiliconSwiftTests'/r['review_alongside']).is_file() or not (root/'Package.swift').exists(),'upstream drift '+r['review_alongside'])
if errors: sys.exit('\n'.join(errors))
print('Handbook OK. Tasks',len(ids),'test routes',len(rows),'skills',len(skills))
