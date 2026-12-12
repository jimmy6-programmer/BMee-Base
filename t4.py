with open(r'D:\Base project\apps\mobile\lib\shared\widgets\artistic_product_card.dart') as f:
    s = f.read()
for name in ['price', 'RWF', 'Price', 'finalPrice']:
    i = s.find(name)
    if i>=0:
        print('===', name, '===')
        print(s[max(0,i-80):i+120])
        break
else:
    print('none')
