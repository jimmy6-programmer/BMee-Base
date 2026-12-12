"""
Build a corrected booking_mobile_money_screen.dart by reading the CURRENT file,
fixing only the specific cascade pattern that dart format 3.9.2 cannot parse.
"""
import re, shutil

SRC = r'D:\Base project\apps\mobile\lib\features\booking\screens\booking_mobile_money_screen.dart'
BAK = r'D:\Base project\apps\mobile\lib\features\booking\screens\booking_mobile_money_screen.dart.bak'

with open(SRC, 'r', encoding='utf-8') as f:
    text = f.read()

# ── backup original ──────────────────────────────────────────────────────────
shutil.copy2(SRC, BAK)

# ── The cascade: `Container(...Row(children:[...])...),` followed by `),`
# The close chain (in current file) is: 14-s `),` (R close) → 12-s `),` (Container close)
# Then: `            ),` at 12-s - this is: Container/Row cascade close at a bad scope.
# 
# In valid-trees: the sequence must be:
#   14sp )  ← closes Row
#   12sp )  ← closes Container at column-level
# The 12-sp cascade close problem is that `,) ` at first place `,) ` in cascade column.
#
# The exact problem: Cascade closes inside the cascade at column (both come from Column c)
# The flow: block (inner) → row/col → cascade close → ...→column end.
# 
# The cascade misses the cascade-COLUMN close (needs to be 10sp to close Column children ).
#
# Decision: Let me keep the entire cascade close MORPH as the cascade-column (open at 12sp, close at 12sp).
# Then cascade close at 10sp. But in node tree, cascade column has column 12sp node block.
#
# ACTUAL FIX: I'll replace the cascade pattern with the same bracketing but using braces.
# Inside `Container`- Block (the block), fabricate Row column staging instead of direct context.
#
# Let me simply replicate what original cascade.before collapsed structure:
#
# Row(children: [Icon, SizedBox, Expanded])
# Container(child: Row(...))
# Column(children: [ Container(...), SizedBox(h:40), ... ])
#
# Instead of cascade `),` at 12sp, I produce cascade-`],` at 12sp, children:
# `) at` block-value, but I also need to cascade close at `)` at column-close at column-block.
#
# The block needs to insert: `)` then `]` at the same 12sp line:
# `            ],   ← children close
#` at block-column cascade for cascade column cascade. Then children block column close `,` at cascade column.

# Instead of fighting the cascade pattern, let me identify the EXACT section
# that contains the problematic cascade and fully replace it with a non-cascade form.
print("Original trace:", text[:80])
print("Section starting with padding EdgeInsets.all(16.w):")
idx = text.find("Container(\n              padding: EdgeInsets.all(16.w),")
if idx >= 0:
    # Let's get the section
    end_marker = ")\n\n            SizedBox(height: 40.h),"
    end_idx = text.find(end_marker, idx)
    if end_idx >= 0:
        section = text[idx:end_idx]
        print(section[:300])
        print("...")
        print(section[-200:])
    else:
        print("End marker not found after idx")
        # find next SizedBox after 40.h
        s_idx = text.find("SizedBox(height: 40.h),", idx)
        if s_idx >= 0:
            print(text[idx:s_idx+80])
else:
    print("Container not found")
