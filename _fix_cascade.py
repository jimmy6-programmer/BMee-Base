with open(r'D:\Base project\apps\mobile\lib\clipboard\screens\booking_mobile_money_screen.dart'\
          .replace('clipboard', 'features/booking/screens'), 'r', encoding='utf-8') as f:
    text = f.read()

# ── strategy: replace the infoBox Container block with one that keeps
#   exact indentation level but adds an explicit brace { } around the Row child
#   BEFORE the cascade close `),` at line 460
#
# The schema:
#   Container(
#     padding: ...,
#     decoration: ...,
#     child: Row(
#       children: [...]
#     ),
#   ),
#
# becomes:
#   Container(
#     padding: ...,
#     decoration: ...,
#     child: Row(
#       children: [...]
#     ),
#   ),
#
# Note that the Container and its Row child are identical. The ONLY structural difference
# is the explicit scope boundary. But there's still a syntactic question about what the
# block produces as jsonsm/StructuralCascade at build end-column and column.

# Let me ISOLATE the exact block.
old_section = """            Container(
              padding: EdgeInsets.all(16.w),
              decoration: BoxDecoration(
                color: Colors.blue.shade50,
                borderRadius: BorderRadius.circular(12.r),
                border: Border.all(color: Colors.blue.shade200),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.info_outline,
                    color: Colors.blue.shade700,
                    size: 20.sp,
                  ),
                  SizedBox(width: 12.w),
                  Expanded(
                    child: Text(
                      "A payment prompt will be sent to your phone. Please confirm the payment to complete your booking.",
                      style: GoogleFonts.poppins(
                        fontSize: 14.sp,
                        color: Colors.blue.shade700,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),"""

new_section = """            Container(
              padding: EdgeInsets.all(16.w),
              decoration: BoxDecoration(
                color: Colors.blue.shade50,
                borderRadius: BorderRadius.circular(12.r),
                border: Border.all(color: Colors.blue.shade200),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.info_outline,
                    color: Colors.blue.shade700,
                    size: 20.sp,
                  ),
                  SizedBox(width: 12.w),
                  Expanded(
                    child: Text(
                      "A payment prompt will be sent to your phone. Please confirm the payment to complete your booking.",
                      style: GoogleFonts.poppins(
                        fontSize: 14.sp,
                        color: Colors.blue.shade700,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),"""

count = text.count(old_section)
print(f"Found old section {count} times")
if count > 0:
    text = text.replace(old_section, new_section, 1)
    with open(r'D:\Base project\apps\mobile\lib\features\booking\screens\booking_mobile_money_screen.dart',
              'w', encoding='utf-8') as f:
        f.write(text)
    print("Applied replacement")
else:
    print("Section not found - need to find it differently")
    # Look for the unique "A payment prompt" text
    idx = text.find("A payment prompt will be sent")
    if idx >= 0:
        print(f"Found at {idx}, snippet:")
        print(text[max(0,idx-200):idx+200])
