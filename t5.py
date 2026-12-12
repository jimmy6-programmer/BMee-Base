with open(r'D:\Base project\apps\mobile\lib\features\home\widgets\home_service_card.dart') as f:
    for i,l in enumerate(f,1):
        if 'provider' in l.lower() and 'count' in l.lower():
            print(i, repr(l))
