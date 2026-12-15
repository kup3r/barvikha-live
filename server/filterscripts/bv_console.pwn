// SA-MP 0.3.7 requires a loaded filterscript with this callback before forwarding
// console commands to the gamemode. open.mp also works without this bridge.
#define FILTERSCRIPT
#include <open.mp>
public OnRconCommand(cmd[])
{
    #pragma unused cmd
    return 0;
}
