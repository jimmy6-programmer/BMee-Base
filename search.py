with open(r'D:\Base project\apps\mobile\lib\shared\widgets\artistic_product_card.dart') as f:
    for i,l in enumerate(f,1):
        if 'price' in l.lower() or 'RWF' in l:
            print(i, l.rstrip())
