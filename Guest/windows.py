import re

def client_window(tree):
    for line in tree.splitlines():
        m=re.match(r'^\s*(0x[0-9a-fA-F]+)\s+.*claude.*?\s+(\d+)x(\d+)[+-]',line,re.I)
        if m and int(m[2])>=320 and int(m[3])>=220:return m[1]
    return None
