with open(r'D:\Base project\apps\mobile\lib\features\products\widgets\product_card.dart') as f:
    for i,l in enumerate(f,1):
        if 'price' in l:
            print(i,l.rstrip())
