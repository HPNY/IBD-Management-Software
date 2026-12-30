export interface JwtUser {
  userId: string;
  phone: string | null;
  deviceId?: string;
  /** parse_session：解析；sync_ciphertext：密文同步；push_register：设备令牌；community/drug_review/geo_community：社区能力 */
  scope?:
    | "full"
    | "parse_session"
    | "sync_ciphertext"
    | "push_register"
    | "community"
    | "drug_review"
    | "geo_community"
    | "doctor"
    | "doctor_grant"
    /** M-28：食谱内容管理端写权限（与 full / community 并列，可单独收回）。 */
    | "content";
  appUserId?: string;
  /** 医生端（M1） */
  role?: string;
  doctorId?: string;
  /** S5-1g：通过 PoP 三元组签发的短会话 JWT 内嵌的公钥指纹（sha256 前 16 字节 hex）。 */
  popKeyHash?: string;
}
