// Pure role rules shared by the admin-roles Edge Function and its tests.
// Plain ES module so both Deno (the function) and Node (tools/ tests) load it.
//
// Roles live in Firebase custom claims, which every database rule and the
// Supabase storage policies already read:
//   role: 'authenticated'   (required by Supabase third-party auth)
//   app_role: inspector (students) | admin (faculty) | consumer | vendor
//   super_admin: true       (an admin who manages roles)

export const ASSIGNABLE_ROLES = ['inspector', 'admin', 'super_admin', 'consumer', 'vendor'];
export const DEFAULT_ROLE = 'consumer';
const DEVICE_ROLES = ['ph_device', 'camera_device'];
const NEEDS_VERIFIED = ['inspector', 'admin', 'super_admin'];

export function parseClaims(customAttributes) {
  if (!customAttributes) return {};
  if (typeof customAttributes === 'object') return customAttributes;
  try {
    const parsed = JSON.parse(customAttributes);
    return parsed && typeof parsed === 'object' ? parsed : {};
  } catch {
    return {};
  }
}

export function roleOf(claims) {
  const c = claims || {};
  // A device marker cannot be overridden by a conflicting human/admin claim.
  if (DEVICE_ROLES.includes(c.app_role)) return c.app_role;
  if (DEVICE_ROLES.includes(c.role)) return c.role;
  const role = c.app_role || (c.role !== 'authenticated' ? c.role : undefined);
  if (role === 'admin' && c.super_admin === true) return 'super_admin';
  return role || 'none';
}

/// A caller is super admin only with a verified email and current claims.
export function isSuperAdmin(account) {
  return Boolean(account)
    && account.emailVerified === true
    && account.disabled !== true
    && roleOf(parseClaims(account.customAttributes)) === 'super_admin';
}

/// Claims to give an account the first time it opens the app, or null when
/// it already has what it needs. Never touches devices or existing roles.
export function defaultClaims(claims) {
  const c = claims || {};
  // Any device marker wins, even when app_role contains a human role.
  if ([c.role, c.app_role].some(value => DEVICE_ROLES.includes(value))) return null;
  const role = roleOf(c);
  if (role === 'super_admin' && (c.app_role !== 'admin' || c.role !== 'authenticated')) {
    return { ...c, role: 'authenticated', app_role: 'admin', super_admin: true };
  }
  if (role !== 'none' && c.role === 'authenticated') return null;
  // Keep a legacy role (e.g. role: 'admin' with no app_role) instead of
  // downgrading it; only accounts with no role at all get the default.
  return { ...c, role: 'authenticated', app_role: c.app_role || (role === 'none' ? DEFAULT_ROLE : role) };
}

export function canProvision(account) {
  return Boolean(account) && account.disabled !== true;
}

/// Returns an error message, or null when the change is allowed.
export function checkRoleChange({ callerUid, target, role }) {
  if (!ASSIGNABLE_ROLES.includes(role)) return 'Unknown role.';
  if (!target) return 'User not found.';
  if (target.localId === callerUid) return 'You cannot change your own role.';
  if (DEVICE_ROLES.includes(roleOf(parseClaims(target.customAttributes)))) {
    return 'Device accounts are managed with tools/set-role.mjs only.';
  }
  if (NEEDS_VERIFIED.includes(role) && target.emailVerified !== true) {
    return "Verify this account's email first.";
  }
  return null;
}

/// New claims for `role`, keeping unrelated claims.
export function claimsFor(existing, role) {
  const next = { ...(existing || {}), role: 'authenticated' };
  delete next.super_admin;
  if (role === 'super_admin') {
    next.app_role = 'admin';
    next.super_admin = true;
  } else {
    next.app_role = role;
  }
  return next;
}

/// Identity Toolkit account → what the app's role screen shows.
export function publicUser(a) {
  const num = (v) => (v === undefined || v === null ? null : Number(v));
  return {
    uid: a.localId,
    email: a.email || null,
    displayName: a.displayName || null,
    emailVerified: a.emailVerified === true,
    disabled: a.disabled === true,
    role: roleOf(parseClaims(a.customAttributes)),
    createdAt: num(a.createdAt),
    lastSignInAt: num(a.lastLoginAt),
  };
}
