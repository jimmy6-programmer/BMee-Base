import os
for root, dirs, files in os.walk(r'D:\Base project\apps\mobile\lib'):
    for f in files:
        if f.endswith('.dart'):
            path = os.path.join(root,f)
            try:
                with open(path, encoding='utf-8', errors='ignore') as fh:
                    c = fh.read()
                if 'pawaPayDepositConfigurationProvider' in c and 'country_provider' not in path:
                    print(path)
                    break
            except:
                pass
