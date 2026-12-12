with open(r'D:\Base project\apps\mobile\lib\features\home\widgets\home_service_card.dart', encoding='utf-8', errors='ignore') as f:
    for i,l in enumerate(f,1):
        if 'price' in l.lower():
            print(i,l.rstrip())
            break
else:
    print('none')
