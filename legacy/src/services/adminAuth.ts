import { User } from '../types';

const ADMIN_EMAILS = new Set([
  'lenguyenminhtriet2077@gmail.com',
  'spytifycorp@gmail.com',
]);
const ADMIN_IDS = new Set([
  'usr_ea9b7b2f6f64c38be1',
  'usr_9481e0971887170122',
]);

export function isAdminUser(user: User | null | undefined): boolean {
  if (!user) return false;
  if (user.id && ADMIN_IDS.has(user.id)) return true;
  const email = typeof user.email === 'string' ? user.email.trim().toLowerCase() : '';
  return Boolean(email && ADMIN_EMAILS.has(email));
}
