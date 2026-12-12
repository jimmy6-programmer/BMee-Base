import sys

path = r"D:\Base project\apps\admin\src\components\admin\pages\ProductsPage.tsx"
with open(path, 'r', encoding='utf-8') as f:
    content = f.read()

old = '''          onOpenChange={(open) => {
            setIsEditDialogOpen(open);
            if (!open) {
            setEditingProduct(null);
            setImageFiles([]);
            setImagePreviews([]);
            setEditImageUrls([]);
            setHasDiscount(false);
            setDiscountType("percentage");
            setDiscountValue("");
            setPromoCode("");
            setStartDate("");
            setEndDate("");
            setEditSelectedCategoryId('');
          }}
          trigger={<div />}'''
new = '''          onOpenChange={(open) => {
            setIsEditDialogOpen(open);
            if (!open) {
              setEditingProduct(null);
              setImageFiles([]);
              setImagePreviews([]);
              setEditImageUrls([]);
              setHasDiscount(false);
              setDiscountType("percentage");
              setDiscountValue("");
              setPromoCode("");
              setStartDate("");
              setEndDate("");
              setEditSelectedCategoryId('');
            }
          }}
          trigger={<div />}'''

if old in content:
    content = content.replace(old, new)
    print('fixed')
else:
    print('notfound')

with open(path, 'w', encoding='utf-8') as f:
    f.write(content)
