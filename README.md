# Bag Lock

Alt-click a bag item to lock that one item. A locked item cannot be sold to a vendor or deleted. You can still equip it, move it, mail it, and trade it.

## Lock one item

Alt-left click the item in your bags.

That lock belongs to the item you clicked. Another item with the same name stays unlocked. Alt-click the same item again to unlock it.

A stack is one item. Locking it locks the whole stack. If you split some off, the new pile starts unlocked.

The tooltip says **Locked**.

## Icons

A gold padlock means you locked that item yourself.

A blue padlock means the item is saved in an equipment set. It stays blue even if you also locked it by hand.

## Gear sets

Gear set locking is on by default. Pieces saved in an equipment set stay locked.

While a set is equipped, Bag Lock remembers those exact pieces. After you take the set off, only those pieces stay locked. Until then, if you have two of the same item, both stay locked so the saved one cannot be sold. Equip the set once and the spare copies unlock.

Alt-click still unlocks one copy.

Turn this off with `/baglock gear`, or with **Lock items saved in a gear set** under Game Menu, AddOns, Bag Lock.

## Commands

`/baglock` or `/lock` prints a short reminder.

`/baglock gear` turns gear-set locking on or off.

`/baglock clear` removes the locks you set. Gear set items stay locked while that option is on.
