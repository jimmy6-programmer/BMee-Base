with open(r'D:\Base project\apps\mobile\lib\features\services\screens\provider_selection_screen.dart') as f:
    lines = f.readlines()
for i,l in enumerate(lines[200:400],201):
    if 'price' in l.lower() or 'Text' in l:
        print(i, repr(l))
