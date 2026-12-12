with open(r'D:\Base project\apps\mobile\lib\features\home\widgets\home_service_card.dart', encoding='utf-8', errors='ignore') as f:
    c=f.read()
idx = c.find('service.description')
if idx>=0:
    print(c[idx:idx+300])
