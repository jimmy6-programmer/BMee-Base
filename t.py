with open(r'D:\Base project\apps\mobile\lib\shared\widgets\artistic_product_card.dart') as f:
    s = f.read()
i = s.find('Book Now')
if i>=0:
    print(s[max(0,i-400):i+150])
else:
    print('no')
