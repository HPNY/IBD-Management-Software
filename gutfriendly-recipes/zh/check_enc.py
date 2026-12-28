import io, re, json
BASE = r'C:\\Users\\huangmingyu\\Desktop\\IBD Management Software\\gutfriendly-recipes\\zh'
raw = open(BASE + r'\\trans\\batch_03_out.json','rb').read()
print('BOM:', raw[:3] == b'\\xef\\xbb\\xbf')
t = raw.decode('utf-8')
print('bytes:', len(raw), 'lines:', t.count(chr(10)))
print('has ``` fence:', '```' in t)
data = json.loads(t)
print('items:', len(data))
TRAD = u'這紫外線婶改變類羅馬金香腸畢業當 guer'  
trad_chars = set(u'romanisation')
bad = [c for c in t if c in set(u'這金森羅馬黄versation')]
print('simplified-only sample:', data[0]['name'], '|', data[0]['steps'][0][:40])
print('total chars:', len(t))
