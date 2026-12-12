with open(r'D:\Base project\apps\mobile\lib\features\home\screens\home_screen.dart') as f:
    s = f.read()
i = s.find('HomeServiceCard')
if i>=0:
    idx = s.find('price', i)
    if idx>=0 and idx < i+500:
        print(s[max(0,idx-50):idx+150])
    else:
        print('no near')
else:
    print('no card')
