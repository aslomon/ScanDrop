import Darwin

enum OriginalArchiveAccess {
    private static let directoryWritePermissions: [acl_perm_t] = [
        ACL_ADD_FILE, ACL_ADD_SUBDIRECTORY, ACL_DELETE_CHILD, ACL_DELETE, ACL_WRITE_ATTRIBUTES,
        ACL_WRITE_EXTATTRIBUTES, ACL_WRITE_SECURITY, ACL_CHANGE_OWNER,
    ]

    static func hasNoWriteGrants(_ descriptor: Int32) -> Bool {
        let mask = directoryWritePermissions.reduce(UInt64(0)) { $0 | UInt64($1.rawValue) }
        return hasNoGrants(descriptor, permissions: mask)
    }

    static func hasNoGrants(_ descriptor: Int32, permissions: UInt64 = .max) -> Bool {
        guard let list = acl_get_fd_np(descriptor, ACL_TYPE_EXTENDED) else {
            return errno == ENOENT || errno == ENOTSUP
        }
        defer { acl_free(UnsafeMutableRawPointer(list)) }
        var entryID = Int32(ACL_FIRST_ENTRY.rawValue)
        var entry: acl_entry_t?
        while acl_get_entry(list, entryID, &entry) == 0 {
            var tag = ACL_UNDEFINED_TAG
            var mask: acl_permset_mask_t = 0
            guard let entry, acl_get_tag_type(entry, &tag) == 0,
                acl_get_permset_mask_np(entry, &mask) == 0
            else { return false }
            if tag == ACL_EXTENDED_ALLOW, mask & permissions != 0 { return false }
            entryID = Int32(ACL_NEXT_ENTRY.rawValue)
        }
        // Darwin uses EINVAL when the ACL contains no more entries.
        return errno == EINVAL
    }

    static func clearInheritedGrants(_ descriptor: Int32) -> Bool {
        if hasNoGrants(descriptor) { return true }
        guard let empty = acl_init(0) else { return false }
        defer { acl_free(UnsafeMutableRawPointer(empty)) }
        return acl_set_fd_np(descriptor, empty, ACL_TYPE_EXTENDED) == 0 && hasNoGrants(descriptor)
    }
}
