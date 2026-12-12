import os
for root, dirs, files in os.walk(r'D:\Base project\apps\mobile\lib'):
    for f in files:
        if f.endswith('.dart'):
            path = os.path.join(root,f)
            try:
                with open(path, encoding='utf-8', errors='ignore') as fh:
                    content = fh.read()
                if 'originalPrice' in content and 'finalPrice' in content and 'service' in content.lower():
                    print(path)
                    break
            except:
                pass
