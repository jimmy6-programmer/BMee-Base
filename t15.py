with open(r'D:\Base project\apps\mobile\lib\features\auth\screens\signup_screen.dart', encoding='utf-8', errors='ignore') as f:
    c=f.read()
idx = c.find('country')
if idx>=0:
    print(c[max(0,idx-150):idx+400])
else:
    print('no')
