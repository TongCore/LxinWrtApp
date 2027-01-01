import re,json
from pathlib import Path
from playwright.sync_api import sync_playwright
source=Path('LxinWrtApp/FactoryPanel.swift').read_text()
js=source.split('let script = """')[1].split('"""')[0]
cases=[json.loads(row) for row in re.findall(r'case \.\w+: return (\[.*?\])',source)]
assert len(cases)==5
with sync_playwright() as p:
    b=p.chromium.launch(executable_path='/usr/bin/chromium',args=['--no-sandbox'])
    page=b.new_page(viewport={'width':390,'height':844})
    for words in cases:
        page.set_content('<button onclick="window.changed=true">登录</button>')
        assert not page.evaluate('(words)=>{'+js+'}',words)
        for nested in [False,True]:
            html=f'<button onclick="top.changed=true">{words[0]}</button>'
            if nested: html=f"<iframe srcdoc='{html}'></iframe>"
            page.set_content(html)
            assert page.evaluate('(words)=>{'+js+'}',words)
            assert not page.evaluate('window.changed')
            assert page.frames[-1].evaluate('document.getAnimations().length')==1
    b.close()
print('15 settings locator cases passed')
