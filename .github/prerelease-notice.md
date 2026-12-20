> [!WARNING]
> **Test build, not yet verified in game.** The offline tests pass, but the recoloring has not been confirmed on a live WoW: Forever client. Please run it with `/cotankglow debug` on and report anything unexpected.
>
> - **Blue** replaces Blizzard's red glow only when exactly one other assigned tank is confirmed tanking that mob and you are not.
> - **Teal** covers only the **late** part of the yellow phase: once that one other tank has actually passed your threat (and nobody else in the group has). The early part of yellow, before anyone has passed you, stays yellow, and a fast taunt swap may skip teal entirely.
> - Units outside your group (allied NPCs, escorts) cannot be checked.
