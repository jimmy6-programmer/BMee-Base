with open(r'D:\Base project\apps\mobile\lib\features\booking\screens\booking_mobile_money_screen.dart', 'r', encoding='utf-8') as f:
    lines = f.readlines()

# The close chain from the Payment Info Box Container:
# L456: '                  ),' (20) - Expanded close
# L457: '                ],' (16) - children list close
# L458: '              ),' (14) - Row close
# L459: '            ),' (12) - Container close
#
# Looking at the trace net=-1 at L541 but depth at 7->6.
# L541 is at the LEVEL where an elevated (14sp) block should NOT exist at that level.
# The "extra close" is closing the Row a second time at level 14.
# 
# In the payment buttons cascade trace:
# L539 = '                  ),' (18sp) = ElevatedButton close
# L540 = '                ),' (16sp) = Expanded close
# L541 = '              ),' (14sp) = supposed to be OTHER EXPANDED CLOSE
# L542 = '              SizedBox(height: 20.h),' (14sp) - BUT THIS IS RIGHT AFTER
#
# But in the payment buttons:
# - Expanded(ElevatedButton) is at 16sp (close at 16sp = L540)
# - THEN what closes at 14sp? 
# - Answer: Looking at cascade trace, L541=14sp is the OTHER Expanded(OutlinedButton) close
#   which was ALREADY closed at L485!
#
# So L541 = duplicate/extra close of the outer Row children list.
# The Row children are: [Expanded(OutlinedButton), SizedBox(16), Expanded(ElevatedButton), SizedBox(20)]
# After Expanded(ElevatedButton) close, Row close should be at 12sp, not 14sp.

# The exact trace block:
# L539 (18): '),'   → ElevatedButton close
# L540 (16): '),'   → Expanded(ElevatedButton) close  
# L541 (14): '),'   ← WRONG - extra close; should be 'Row close' at 12sp instead
# L542 (14): 'SizedBox(h:20)' ← this is WRONG for children list; should be 14sp

# Looking at real indent trace:
# Row opens at 12sp (L464)
# Row children:[ at 14sp (L465)
# 
# After Expanded(ElevatedButton) is closed:
# 14sp (row children) children still expect more children OR a `]`
# 
# Row children: [Expanded(cancel), SizedBox(16.w), Expanded(pay), SizedBox(20.h)]
# After Expanded(pay) [18sp = L486 to L541]:
# Need to close Expanded(pay) at 16sp ✓ (L540)
# Need Row close at 12sp (after children `]`)
# Then SizedBox(20.h) at 12sp would be OUTSIDE Row children list

# But L542 shows Sized box inside Row children list? At cascade 14sp = cascade.
# 
# FINAL DIAGNOSIS: The 'Extra Close) at 14sp (L541) is closing what's ALREADY open
# at column. This makes the parser think the Row children[ close inside the 
# 'Column children[' at cascade.

print("The issue: Extra '),' close at L541 that's at column level 14, not 12")
print("This makes dart format think Column(children:[ was opened a second time")
