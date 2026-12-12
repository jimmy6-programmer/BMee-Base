import os
for root, dirs, files in os.walk(r'D:\Base project\apps\mobile\lib'):
    for f in files:
        if 'country' in f.lower():
            path = os.path.join(root,f)
            print(path)
