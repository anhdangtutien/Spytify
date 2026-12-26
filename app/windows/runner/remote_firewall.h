#ifndef RUNNER_REMOTE_FIREWALL_H_
#define RUNNER_REMOTE_FIREWALL_H_

#include <windows.h>

// Command line flag that makes a short-lived elevated copy of the app add the
// firewall rule and exit.
inline constexpr wchar_t kAllowRemoteFlag[] = L"--allow-remote-firewall";

// Whether Windows Firewall lets phones on the local network reach this app.
// Returns true when the policy cannot be read, so nobody is asked for nothing.
bool IsRemoteAllowedByFirewall();

// Allows incoming TCP from the local subnet to this app only. Needs elevation.
bool AddRemoteFirewallRule();

// Asks for administrator approval and adds the rule. Blocks until it is done.
bool RequestRemoteFirewallRule(HWND owner);

#endif  // RUNNER_REMOTE_FIREWALL_H_
