#include "remote_firewall.h"

#include <netfw.h>
#include <oleauto.h>
#include <shellapi.h>
#include <wrl/client.h>

#include <string>

namespace {

using Microsoft::WRL::ComPtr;

constexpr wchar_t kRuleName[] = L"Spytify Remote";

class Bstr {
 public:
  Bstr() = default;
  explicit Bstr(const wchar_t* text) : value_(::SysAllocString(text)) {}
  ~Bstr() { ::SysFreeString(value_); }
  Bstr(const Bstr&) = delete;
  Bstr& operator=(const Bstr&) = delete;

  BSTR get() const { return value_; }
  BSTR* out() { return &value_; }

 private:
  BSTR value_ = nullptr;
};

std::wstring ExecutablePath() {
  std::wstring path(32768, L'\0');
  const DWORD length = ::GetModuleFileNameW(nullptr, path.data(),
                                            static_cast<DWORD>(path.size()));
  path.resize(length < path.size() ? length : 0);
  return path;
}

bool IsSamePath(BSTR rule_path, const std::wstring& path) {
  if (!rule_path) return false;
  std::wstring expanded(32768, L'\0');
  const DWORD length = ::ExpandEnvironmentStringsW(
      rule_path, expanded.data(), static_cast<DWORD>(expanded.size()));
  if (length == 0 || length > expanded.size()) return false;
  return ::CompareStringOrdinal(expanded.c_str(), -1, path.c_str(), -1,
                                TRUE) == CSTR_EQUAL;
}

ComPtr<INetFwPolicy2> OpenPolicy() {
  ComPtr<INetFwPolicy2> policy;
  ::CoCreateInstance(__uuidof(NetFwPolicy2), nullptr, CLSCTX_INPROC_SERVER,
                     IID_PPV_ARGS(&policy));
  return policy;
}

// Calls |visit| for every enabled incoming TCP rule written for this app.
// Returns false when the rules cannot be listed.
template <typename Visitor>
bool ForEachOwnRule(INetFwPolicy2* policy, Visitor visit) {
  const std::wstring path = ExecutablePath();
  ComPtr<INetFwRules> rules;
  ComPtr<IUnknown> unknown;
  ComPtr<IEnumVARIANT> list;
  if (path.empty() || FAILED(policy->get_Rules(&rules)) ||
      FAILED(rules->get__NewEnum(&unknown)) || FAILED(unknown.As(&list))) {
    return false;
  }
  VARIANT item;
  ::VariantInit(&item);
  while (list->Next(1, &item, nullptr) == S_OK) {
    ComPtr<INetFwRule> rule;
    if (item.vt == VT_DISPATCH && item.pdispVal) {
      item.pdispVal->QueryInterface(IID_PPV_ARGS(&rule));
    }
    ::VariantClear(&item);
    if (!rule) continue;
    Bstr application;
    VARIANT_BOOL enabled = VARIANT_FALSE;
    NET_FW_RULE_DIRECTION direction = NET_FW_RULE_DIR_OUT;
    long protocol = 0;
    if (FAILED(rule->get_ApplicationName(application.out())) ||
        !IsSamePath(application.get(), path) ||
        FAILED(rule->get_Enabled(&enabled)) || enabled == VARIANT_FALSE ||
        FAILED(rule->get_Direction(&direction)) ||
        direction != NET_FW_RULE_DIR_IN ||
        FAILED(rule->get_Protocol(&protocol)) ||
        (protocol != NET_FW_IP_PROTOCOL_TCP &&
         protocol != NET_FW_IP_PROTOCOL_ANY)) {
      continue;
    }
    visit(rule.Get());
  }
  return true;
}

}  // namespace

bool IsRemoteAllowedByFirewall() {
  const ComPtr<INetFwPolicy2> policy = OpenPolicy();
  long active = 0;
  if (!policy || FAILED(policy->get_CurrentProfileTypes(&active))) return true;

  // Only the profiles in use whose firewall turns unknown connections away.
  long guarded = 0;
  for (const NET_FW_PROFILE_TYPE2 profile :
       {NET_FW_PROFILE2_DOMAIN, NET_FW_PROFILE2_PRIVATE,
        NET_FW_PROFILE2_PUBLIC}) {
    VARIANT_BOOL on = VARIANT_FALSE;
    NET_FW_ACTION fallback = NET_FW_ACTION_ALLOW;
    if ((active & profile) &&
        SUCCEEDED(policy->get_FirewallEnabled(profile, &on)) &&
        on != VARIANT_FALSE &&
        SUCCEEDED(policy->get_DefaultInboundAction(profile, &fallback)) &&
        fallback == NET_FW_ACTION_BLOCK) {
      guarded |= profile;
    }
  }

  long allowed = 0;
  long blocked = 0;
  const bool listed = ForEachOwnRule(policy.Get(), [&](INetFwRule* rule) {
    long profiles = 0;
    NET_FW_ACTION action = NET_FW_ACTION_BLOCK;
    if (FAILED(rule->get_Profiles(&profiles)) ||
        FAILED(rule->get_Action(&action))) {
      return;
    }
    (action == NET_FW_ACTION_ALLOW ? allowed : blocked) |= profiles;
  });
  if (!listed) return true;
  // A block rule always wins over an allow rule.
  return (guarded & ~allowed) == 0 && (active & blocked) == 0;
}

bool AddRemoteFirewallRule() {
  const ComPtr<INetFwPolicy2> policy = OpenPolicy();
  const std::wstring path = ExecutablePath();
  ComPtr<INetFwRules> rules;
  ComPtr<INetFwRule> rule;
  if (!policy || path.empty() || FAILED(policy->get_Rules(&rules)) ||
      FAILED(::CoCreateInstance(__uuidof(NetFwRule), nullptr,
                                CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&rule)))) {
    return false;
  }

  // Windows leaves these behind when its own prompt was dismissed.
  ForEachOwnRule(policy.Get(), [](INetFwRule* own) {
    NET_FW_ACTION action = NET_FW_ACTION_ALLOW;
    if (SUCCEEDED(own->get_Action(&action)) && action == NET_FW_ACTION_BLOCK) {
      own->put_Enabled(VARIANT_FALSE);
    }
  });

  const Bstr name(kRuleName);
  const Bstr application(path.c_str());
  const Bstr local_subnet(L"LocalSubnet");
  return SUCCEEDED(rule->put_Name(name.get())) &&
         SUCCEEDED(rule->put_ApplicationName(application.get())) &&
         SUCCEEDED(rule->put_Protocol(NET_FW_IP_PROTOCOL_TCP)) &&
         SUCCEEDED(rule->put_RemoteAddresses(local_subnet.get())) &&
         SUCCEEDED(rule->put_Direction(NET_FW_RULE_DIR_IN)) &&
         SUCCEEDED(rule->put_Profiles(NET_FW_PROFILE2_ALL)) &&
         SUCCEEDED(rule->put_Action(NET_FW_ACTION_ALLOW)) &&
         SUCCEEDED(rule->put_Enabled(VARIANT_TRUE)) &&
         SUCCEEDED(rules->Add(rule.Get()));
}

bool RequestRemoteFirewallRule(HWND owner) {
  const std::wstring path = ExecutablePath();
  if (path.empty()) return false;
  SHELLEXECUTEINFOW info = {};
  info.cbSize = sizeof(info);
  info.fMask = SEE_MASK_NOCLOSEPROCESS | SEE_MASK_NOASYNC;
  info.hwnd = owner;
  info.lpVerb = L"runas";
  info.lpFile = path.c_str();
  info.lpParameters = kAllowRemoteFlag;
  info.nShow = SW_HIDE;
  if (!::ShellExecuteExW(&info) || !info.hProcess) return false;
  ::WaitForSingleObject(info.hProcess, 15000);
  ::CloseHandle(info.hProcess);
  return IsRemoteAllowedByFirewall();
}
