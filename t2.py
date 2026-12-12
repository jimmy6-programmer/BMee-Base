with open(r'D:\Base project\apps\mobile\lib\features\services\screens\provider_selection_screen.dart') as f:
    s = f.read()
idx = s.find('finalPrice')
if idx>=0:
    print(repr(s[max(0,idx-200):idx+300]))
