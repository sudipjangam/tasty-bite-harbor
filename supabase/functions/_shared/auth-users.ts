/**
 * Paginated Auth user lookup by email (case-insensitive).
 * Avoids the default 50-user page limit on `auth.admin.listUsers()`.
 */
export async function findAuthUserByEmail(
  supabaseAdmin: any,
  email: string,
): Promise<any | null> {
  const normalized = email.trim().toLowerCase();
  const perPage = 1000;
  let page = 1;

  while (true) {
    const { data, error } = await supabaseAdmin.auth.admin.listUsers({
      page,
      perPage,
    });
    if (error) {
      throw error;
    }

    const users = data?.users ?? [];
    const match = users.find(
      (u: any) => u.email?.toLowerCase() === normalized,
    );
    if (match) return match;
    if (users.length < perPage) return null;
    page += 1;
  }
}
