with open(r'D:\Base project\apps\mobile\lib\features\home\widgets\home_service_card.dart') as f:
    content = f.read()
# look for price related
idx = content.find('price')
if idx >=0:
    print(content[max(0,idx-50):idx+200])
else:
    print('no')
