import os
for root, dirs, files in os.walk(r'D:\Base project\apps\mobile\lib'):
    for f in files:
        if f.endswith('.dart'):
            path = os.path.join(root,f)
            try:
                with open(path, encoding='utf-8', errors='ignore') as fh:
                    c = fh.read()
                if 'country' in c.lower() and ('available' in c.lower() or 'enabled' in c.lower() or 'disabled' in c.lower() or 'coming' in c.lower()):
                    print(path)
                    break
            except:
                pass
