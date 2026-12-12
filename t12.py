with open(r'D:\Base project\apps\mobile\lib\features\services\screens\services_screen.dart') as f:
    lines = f.readlines()
for i,l in enumerate(lines[120:170],121):
    print(i,l.rstrip())
