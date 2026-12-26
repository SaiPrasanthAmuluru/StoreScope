import Foundation

/// Describes one page of records to fetch: how far in, how many, in what
/// order, and (eventually) which rows match a search term.
///
/// `pageSize` defaults to 50 per the PRD's fixed page size (A5): opening a
/// list costs one page regardless of table size.
public struct RecordQuery: Sendable {
    public var offset: Int
    public var pageSize: Int
    /// The attribute to sort by. Rows with equal values, or all rows when
    /// this is `nil`, are ordered by object ID.
    public var sortKey: String?
    public var sortAscending: Bool
    public var searchText: String?

    public init(
        offset: Int = 0,
        pageSize: Int = 50,
        sortKey: String? = nil,
        sortAscending: Bool = true,
        searchText: String? = nil
    ) {
        self.offset = offset
        self.pageSize = pageSize
        self.sortKey = sortKey
        self.sortAscending = sortAscending
        self.searchText = searchText
    }
}
