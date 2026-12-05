# AquaSense user access matrix

Applies after reviewed rule/policy deployment and trusted claim provisioning.
Super admin is app_role=admin plus super_admin=true. Ordinary provisioning uses
app_role=consumer and role=authenticated; the client cannot select a privileged role.

| Account | Own image/inspection | Own manual pH | Shared telemetry/readings | Station/diagnostics | Role management |
|---|---|---|---|---|---|
| Verified consumer | Allow | Allow | Read | Deny | Deny |
| Verified vendor | Allow | Allow | Read | Deny | Deny |
| Verified inspector | Allow | Allow | Read | Existing staff access | Deny |
| Verified admin | Allow; authorized private evidence review | Allow | Read | Existing admin access | Deny |
| Verified super admin | Admin privileges | Allow | Read | Existing admin access | Allow |
| Unverified human | No cloud evidence writes | Deny | Deny | Deny | Deny |
| Anonymous | Deny | Deny | Deny | Deny | Deny |
| Disabled/deleted human | Reload/token refresh/backend provisioning reject | Deny on app path | No fresh token | Deny on app path | Backend rejects |
| pH device | Deny human evidence | Deny | Own authorized hardware writes only | Own sensor_tests only | Deny |
| Camera device | Deny human evidence | Deny | No pH writes | Existing camera integration | Deny |

All normal History queries filter createdBy=Firebase UID. Other owners' private
metadata/images are denied; explicitly authorized admin review remains possible.
Telemetry and readings remain shared monitoring data for verified humans.
Owners can revise human metadata or soft-delete inspections using existing
revision/evidence protections. Cloud measurements remain immutable. Storage
UPDATE/overwrite is denied. Storage hard deletion remains staff-owner-only;
ordinary users soft-delete metadata and cannot destroy image evidence.

Disabled accounts with an already issued JWT: see the audit's revocation limit.
No claim-only emulator test proves immediate invalidation of a real disabled
account's unexpired token at Supabase. This remains a deployment acceptance gate.
