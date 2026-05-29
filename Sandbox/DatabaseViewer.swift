//
//  DatabaseViewer.swift
//  Private Viewer
//
//  Lightweight SQLite viewer (DBeaver-lite):
//  - Table list
//  - Column types + indexes (detailed: columns + unique flag)
//  - Row browsing (paged, user-configurable: 25/50/75/100)
//  - SQL query runner (read-only by default; optional writes with warning)
//  - Export CSV via Share sheet
//

import SwiftUI
import SQLite3

struct DBTableInfo: Identifiable {
    let id: String
    let name: String
    let type: String
}

struct DBColumnInfo: Identifiable {
    let id: String
    let name: String
    let type: String
    let notNull: Bool
    let defaultValue: String?
    let isPrimaryKey: Bool
}

struct DBIndexInfo: Identifiable {
    let id: String
    let name: String
    let isUnique: Bool
    let columns: [String]
}

struct DBRow: Identifiable {
    let id = UUID()
    let values: [String: String]
}

final class SQLiteDB: @unchecked Sendable {
    private(set) var db: OpaquePointer? = nil
    let url: URL
    
    init(url: URL) {
        self.url = url
    }
    
    deinit {
        close()
    }
    
    func open(readOnly: Bool) throws {
        close()
        let flags = readOnly ? SQLITE_OPEN_READONLY : (SQLITE_OPEN_READWRITE)
        var handle: OpaquePointer?
        let rc = sqlite3_open_v2(url.path, &handle, flags, nil)
        if rc != SQLITE_OK {
            let msg = String(cString: sqlite3_errmsg(handle))
            sqlite3_close(handle)
            throw NSError(domain: "SQLiteDB", code: Int(rc), userInfo: [NSLocalizedDescriptionKey: msg])
        }
        db = handle
    }
    
    func close() {
        if let db {
            sqlite3_close(db)
            self.db = nil
        }
    }
    
    func scalarString(_ sql: String) throws -> String? {
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        let rc = sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        if rc != SQLITE_OK { throw lastError(rc) }
        if sqlite3_step(stmt) == SQLITE_ROW {
            if let c = sqlite3_column_text(stmt, 0) { return String(cString: c) }
        }
        return nil
    }
    
    func queryRows(_ sql: String, maxRows: Int = 500) throws -> ([[String: String]], [String]) {
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        
        let rc = sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        if rc != SQLITE_OK { throw lastError(rc) }
        
        let colCount = sqlite3_column_count(stmt)
        var columns: [String] = []
        columns.reserveCapacity(Int(colCount))
        for i in 0..<colCount {
            let name = sqlite3_column_name(stmt, i)
            columns.append(name != nil ? String(cString: name!) : "col\(i)")
        }
        
        var rows: [[String: String]] = []
        rows.reserveCapacity(min(maxRows, 100))
        
        var rowNum = 0
        while sqlite3_step(stmt) == SQLITE_ROW {
            rowNum += 1
            if rowNum > maxRows { break }
            var row: [String: String] = [:]
            row.reserveCapacity(columns.count)
            
            for i in 0..<colCount {
                let colName = columns[Int(i)]
                let type = sqlite3_column_type(stmt, i)
                switch type {
                case SQLITE_INTEGER:
                    row[colName] = String(sqlite3_column_int64(stmt, i))
                case SQLITE_FLOAT:
                    row[colName] = String(sqlite3_column_double(stmt, i))
                case SQLITE_TEXT:
                    if let c = sqlite3_column_text(stmt, i) {
                        row[colName] = String(cString: c)
                    } else {
                        row[colName] = ""
                    }
                case SQLITE_BLOB:
                    let bytes = sqlite3_column_bytes(stmt, i)
                    row[colName] = "<BLOB \(bytes) bytes>"
                case SQLITE_NULL:
                    row[colName] = "NULL"
                default:
                    row[colName] = ""
                }
            }
            
            rows.append(row)
        }
        
        return (rows, columns)
    }
    
    func exec(_ sql: String) throws {
        var err: UnsafeMutablePointer<Int8>?
        let rc = sqlite3_exec(db, sql, nil, nil, &err)
        if rc != SQLITE_OK {
            let msg = err != nil ? String(cString: err!) : "SQLite error"
            sqlite3_free(err)
            throw NSError(domain: "SQLiteDB", code: Int(rc), userInfo: [NSLocalizedDescriptionKey: msg])
        }
    }
    
    private func lastError(_ rc: Int32) -> NSError {
        let msg = db != nil ? String(cString: sqlite3_errmsg(db)) : "SQLite error"
        return NSError(domain: "SQLiteDB", code: Int(rc), userInfo: [NSLocalizedDescriptionKey: msg])
    }
}

final class DatabaseViewerViewModel: ObservableObject {
    @Published var tables: [DBTableInfo] = []
    @Published var selectedTable: DBTableInfo?
    
    @Published var columns: [DBColumnInfo] = []
    @Published var indexes: [DBIndexInfo] = []
    
    @Published var rows: [DBRow] = []
    @Published var rowColumns: [String] = []
    @Published var pageSize: Int = 50
    @Published var page: Int = 0
    
    // User-configurable page sizes
    static let pageSizeOptions: [Int] = [25, 50, 75, 100]
    
    @Published var sqlText: String = ""
    @Published var queryRows: [DBRow] = []
    @Published var queryColumns: [String] = []
    
    @Published var allowWrites: Bool = false
    @Published var statusText: String = ""
    @Published var errorText: String?
    @Published var isBusy: Bool = false
    
    @Published var exportURL: URL?
    @Published var showingExportSheet: Bool = false
    
    private let db: SQLiteDB
    
    init(url: URL) {
        self.db = SQLiteDB(url: url)
        self.sqlText = "SELECT name, type, sql FROM sqlite_master ORDER BY type, name;"
    }
    
    func open() {
        isBusy = true
        errorText = nil
        statusText = "Opening database…"
        
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try self.db.open(readOnly: !self.allowWrites)
                try self.loadTables()
                DispatchQueue.main.async {
                    self.isBusy = false
                    self.statusText = self.allowWrites ? "Opened (read-write)." : "Opened (read-only)."
                }
            } catch {
                DispatchQueue.main.async {
                    self.isBusy = false
                    self.errorText = error.localizedDescription
                    self.statusText = ""
                }
            }
        }
    }
    
    func refreshTable() {
        guard let t = selectedTable else { return }
        isBusy = true
        errorText = nil
        statusText = "Loading \(t.name)…"
        
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try self.loadTableSchema(table: t.name)
                try self.loadTableRows(table: t.name)
                DispatchQueue.main.async {
                    self.isBusy = false
                    self.statusText = "Loaded \(t.name)."
                }
            } catch {
                DispatchQueue.main.async {
                    self.isBusy = false
                    self.errorText = error.localizedDescription
                    self.statusText = ""
                }
            }
        }
    }
    
    func nextPage() {
        page += 1
        refreshTable()
    }
    
    func prevPage() {
        page = max(0, page - 1)
        refreshTable()
    }
    
    func runSQL() {
        isBusy = true
        errorText = nil
        statusText = "Running SQL…"
        
        let sql = sqlText.trimmingCharacters(in: .whitespacesAndNewlines)
        
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                if !self.allowWrites && !self.isReadOnlySQL(sql) {
                    throw NSError(domain: "DBViewer", code: 1, userInfo: [NSLocalizedDescriptionKey: "Read-only mode is ON. Only SELECT/PRAGMA/WITH queries are allowed."])
                }
                
                // For write statements, just exec and show status
                if self.allowWrites && !self.isSelectLike(sql) {
                    try self.db.exec(sql)
                    try self.loadTables()
                    DispatchQueue.main.async {
                        self.isBusy = false
                        self.statusText = "Executed."
                        self.queryRows = []
                        self.queryColumns = []
                    }
                    return
                }
                
                let (rawRows, cols) = try self.db.queryRows(sql, maxRows: 500)
                let mapped = rawRows.map { DBRow(values: $0) }
                DispatchQueue.main.async {
                    self.isBusy = false
                    self.queryColumns = cols
                    self.queryRows = mapped
                    self.statusText = "Returned \(mapped.count) rows."
                }
            } catch {
                DispatchQueue.main.async {
                    self.isBusy = false
                    self.errorText = error.localizedDescription
                    self.statusText = ""
                }
            }
        }
    }
    
    func exportCurrentToCSV(isQuery: Bool) {
        let cols = isQuery ? queryColumns : rowColumns
        let dataRows = isQuery ? queryRows : rows
        guard !cols.isEmpty else { return }
        
        do {
            let csv = makeCSV(columns: cols, rows: dataRows)
            let temp = FileManager.default.temporaryDirectory
            let name = "export-\(Int(Date().timeIntervalSince1970)).csv"
            let url = temp.appendingPathComponent(name)
            try csv.write(to: url, atomically: true, encoding: .utf8)
            exportURL = url
            showingExportSheet = true
        } catch {
            errorText = error.localizedDescription
        }
    }
    
    // MARK: - Internals
    
    private func loadTables() throws {
        let sql = """
        SELECT name, type
        FROM sqlite_master
        WHERE type IN ('table','view') AND name NOT LIKE 'sqlite_%'
        ORDER BY type, name;
        """
        let (rawRows, _) = try db.queryRows(sql, maxRows: 5000)
        let list = rawRows.compactMap { row -> DBTableInfo? in
            guard let name = row["name"], let type = row["type"] else { return nil }
            return DBTableInfo(id: name, name: name, type: type)
        }
        DispatchQueue.main.async {
            self.tables = list
            if self.selectedTable == nil, let first = list.first {
                self.selectedTable = first
            }
        }
        if let selectedTable {
            try loadTableSchema(table: selectedTable.name)
            try loadTableRows(table: selectedTable.name)
        }
    }
    
    private func loadTableSchema(table: String) throws {
        // Columns
        let pragma = "PRAGMA table_info('\(table.replacingOccurrences(of: "'", with: "''"))');"
        let (rawCols, _) = try db.queryRows(pragma, maxRows: 2000)
        let cols: [DBColumnInfo] = rawCols.compactMap { row in
            let name = row["name"] ?? ""
            let type = row["type"] ?? ""
            let notNull = (row["notnull"] ?? "0") != "0"
            let dflt = row["dflt_value"]
            let pk = (row["pk"] ?? "0") != "0"
            return DBColumnInfo(
                id: name,
                name: name,
                type: type,
                notNull: notNull,
                defaultValue: dflt == "NULL" ? nil : dflt,
                isPrimaryKey: pk
            )
        }
        
        // Indexes (detailed: columns + unique flag)
        let indexListSQL = "PRAGMA index_list('\(table.replacingOccurrences(of: "'", with: "''"))');"
        let (rawIdx, _) = try db.queryRows(indexListSQL, maxRows: 2000)
        var idxInfos: [DBIndexInfo] = []
        for row in rawIdx {
            guard let name = row["name"] else { continue }
            let unique = (row["unique"] ?? "0") != "0"
            let idxInfoSQL = "PRAGMA index_info('\(name.replacingOccurrences(of: "'", with: "''"))');"
            let (rawInfo, _) = try db.queryRows(idxInfoSQL, maxRows: 2000)
            let cols = rawInfo.compactMap { $0["name"] }
            idxInfos.append(DBIndexInfo(id: name, name: name, isUnique: unique, columns: cols))
        }
        
        DispatchQueue.main.async {
            self.columns = cols
            self.indexes = idxInfos
        }
    }
    
    private func loadTableRows(table: String) throws {
        let safe = table.replacingOccurrences(of: "\"", with: "\"\"")
        let offset = page * pageSize
        let sql = "SELECT * FROM \"\(safe)\" LIMIT \(pageSize) OFFSET \(offset);"
        let (rawRows, cols) = try db.queryRows(sql, maxRows: pageSize)
        DispatchQueue.main.async {
            self.rowColumns = cols
            self.rows = rawRows.map { DBRow(values: $0) }
        }
    }
    
    private func isReadOnlySQL(_ sql: String) -> Bool {
        isSelectLike(sql) || sql.lowercased().hasPrefix("pragma")
    }
    
    private func isSelectLike(_ sql: String) -> Bool {
        let s = sql.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return s.hasPrefix("select") || s.hasPrefix("with")
    }
    
    private func makeCSV(columns: [String], rows: [DBRow]) -> String {
        func escape(_ s: String) -> String {
            if s.contains(",") || s.contains("\"") || s.contains("\n") {
                return "\"\(s.replacingOccurrences(of: "\"", with: "\"\""))\""
            }
            return s
        }
        
        var out = columns.map(escape).joined(separator: ",") + "\n"
        for row in rows {
            let line = columns.map { escape(row.values[$0] ?? "") }.joined(separator: ",")
            out += line + "\n"
        }
        return out
    }
}

struct DatabaseViewer: View {
    let file: HTMLFile
    @StateObject private var vm: DatabaseViewerViewModel
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var mobileTab: MobileTab = .rows
    @State private var showTablePicker = false
    
    private enum MobileTab: String, CaseIterable, Identifiable {
        case rows = "Rows"
        case schema = "Schema"
        case sql = "SQL"
        
        var id: String { rawValue }
    }
    
    init(file: HTMLFile) {
        self.file = file
        _vm = StateObject(wrappedValue: DatabaseViewerViewModel(url: file.fileURL))
    }
    
    var body: some View {
        VStack(spacing: 0) {
            header
            
            // Warning banner for write mode
            if vm.allowWrites {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.black)
                    Text("Write mode enabled. If connected to cloud, bucket, or repo may cause crash.")
                        .font(.caption)
                        .foregroundColor(.black)
                    Spacer()
                }
                .padding(8)
                .background(Color.yellow)
            }
            
            Divider()
            bodyContent
        }
        .onAppear {
            vm.open()
        }
        .sheet(isPresented: $vm.showingExportSheet) {
            if let url = vm.exportURL {
                ShareSheet(items: [url])
            }
        }
        .sheet(isPresented: $showTablePicker) {
            NavigationView {
                tableListView
                    .navigationTitle("Select Table")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("Done") { showTablePicker = false }
                        }
                    }
            }
        }
    }
    
    private var header: some View {
        VStack(spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Database Viewer")
                        .font(.headline)
                    Text(file.fileName)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                
                // Read/Write toggle with label
                HStack(spacing: 6) {
                    Text(vm.allowWrites ? "Read-Write" : "Read-Only")
                        .font(.caption)
                        .foregroundColor(vm.allowWrites ? .red : .green)
                    Toggle("", isOn: $vm.allowWrites)
                        .labelsHidden()
                        .tint(.red)
                        .onChange(of: vm.allowWrites) { _ in
                            vm.open()
                        }
                }
            }
            
            if vm.isBusy {
                ProgressView(vm.statusText.isEmpty ? "Working…" : vm.statusText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if let err = vm.errorText {
                Text(err)
                    .font(.caption)
                    .foregroundColor(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if !vm.statusText.isEmpty {
                Text(vm.statusText)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding()
        .background(Color(uiColor: .systemGray6))
    }
    
    @ViewBuilder
    private var bodyContent: some View {
        if horizontalSizeClass == .compact {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Button {
                        showTablePicker = true
                    } label: {
                        Label(vm.selectedTable?.name ?? "Tables", systemImage: "tablecells")
                            .lineLimit(1)
                    }
                    .buttonStyle(.bordered)
                    
                    Spacer()
                    
                    ForEach(MobileTab.allCases) { tab in
                        Button(tab.rawValue) {
                            mobileTab = tab
                        }
                        .buttonStyle(.bordered)
                        .tint(mobileTab == tab ? .blue : .gray)
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
                
                switch mobileTab {
                case .rows:
                    rowsSection
                case .schema:
                    schemaSection
                case .sql:
                    sqlSection
                }
            }
        } else {
            GeometryReader { geo in
                HStack(spacing: 0) {
                    tableListView
                        .frame(width: min(280, max(180, geo.size.width * 0.24)))
                    
                    Divider()
                    
                    // Right: details
                    VStack(spacing: 0) {
                        rowsSection
                        Divider()
                        schemaSection
                        Divider()
                        sqlSection
                    }
                }
            }
        }
    }
    
    private var tableListView: some View {
        List(selection: Binding(get: { vm.selectedTable?.id }, set: { newId in
            if let newId, let t = vm.tables.first(where: { $0.id == newId }) {
                vm.selectedTable = t
                vm.page = 0
                vm.refreshTable()
                showTablePicker = false
            }
        })) {
            Section("Tables") {
                ForEach(vm.tables) { t in
                    HStack {
                        Image(systemName: t.type == "view" ? "eye" : "tablecells")
                            .foregroundColor(.blue)
                        Text(t.name)
                            .lineLimit(1)
                    }
                    .tag(t.id)
                }
            }
        }
    }
    
    private var schemaSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Schema")
                    .font(.headline)
                Spacer()
                if let t = vm.selectedTable {
                    Text(t.type.uppercased())
                        .font(.caption2.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.blue.opacity(0.15))
                        .cornerRadius(6)
                }
            }
            
            ScrollView(.horizontal, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Columns")
                        .font(.subheadline.bold())
                    ForEach(vm.columns) { c in
                        HStack(spacing: 10) {
                            Text(c.name)
                                .font(.system(.caption, design: .monospaced))
                                .frame(width: 180, alignment: .leading)
                            Text(c.type.isEmpty ? "?" : c.type)
                                .font(.caption)
                                .foregroundColor(.secondary)
                            if c.isPrimaryKey {
                                Text("PK")
                                    .font(.caption2.bold())
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.green)
                                    .cornerRadius(6)
                            }
                            if c.notNull {
                                Text("NOT NULL")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    
                    if !vm.indexes.isEmpty {
                        Divider().padding(.vertical, 6)
                        Text("Indexes")
                            .font(.subheadline.bold())
                        ForEach(vm.indexes) { idx in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 8) {
                                    Text(idx.name)
                                        .font(.system(.caption, design: .monospaced))
                                    Text("→")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                    Text(idx.columns.joined(separator: ", "))
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                    if idx.isUnique {
                                        Text("UNIQUE")
                                            .font(.caption2.bold())
                                            .foregroundColor(.white)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.purple)
                                            .cornerRadius(6)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Color(uiColor: .systemBackground))
    }
    
    private var rowsSection: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Rows")
                    .font(.headline)
                Spacer()
                
                // Page size picker
                Picker("Page Size", selection: $vm.pageSize) {
                    ForEach(DatabaseViewerViewModel.pageSizeOptions, id: \.self) { size in
                        Text("\(size)").tag(size)
                    }
                }
                .pickerStyle(.menu)
                .onChange(of: vm.pageSize) { _ in
                    vm.page = 0
                    vm.refreshTable()
                }
                
                Button(action: { vm.exportCurrentToCSV(isQuery: false) }) {
                    Label("Export CSV", systemImage: "square.and.arrow.up")
                }
                .disabled(vm.rows.isEmpty)
                
                HStack(spacing: 8) {
                    Button(action: vm.prevPage) { Image(systemName: "chevron.left") }
                        .disabled(vm.page == 0 || vm.isBusy)
                    Text("Page \(vm.page + 1)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Button(action: vm.nextPage) { Image(systemName: "chevron.right") }
                        .disabled(vm.isBusy || vm.rows.isEmpty)
                }
            }
            .padding(.horizontal)
            
            if vm.rowColumns.isEmpty {
                Text("Pick a table to browse rows.")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView([.horizontal, .vertical]) {
                    VStack(alignment: .leading, spacing: 0) {
                        // Header row
                        HStack(spacing: 0) {
                            ForEach(vm.rowColumns, id: \.self) { col in
                                Text(col)
                                    .font(.caption.bold())
                                    .frame(width: 180, alignment: .leading)
                                    .padding(6)
                                    .background(Color(uiColor: .systemGray6))
                                    .border(Color(uiColor: .systemGray4), width: 0.5)
                            }
                        }
                        
                        ForEach(vm.rows) { row in
                            HStack(spacing: 0) {
                                ForEach(vm.rowColumns, id: \.self) { col in
                                    Text(row.values[col] ?? "")
                                        .font(.system(.caption, design: .monospaced))
                                        .frame(width: 180, alignment: .leading)
                                        .padding(6)
                                        .border(Color(uiColor: .systemGray5), width: 0.5)
                                }
                            }
                        }
                    }
                    .padding(.horizontal)
                }
            }
        }
        .padding(.vertical, 8)
        .background(Color(uiColor: .systemBackground))
    }
    
    private var sqlSection: some View {
        VStack(spacing: 8) {
            HStack {
                Text("SQL")
                    .font(.headline)
                Spacer()
                Button(action: { vm.exportCurrentToCSV(isQuery: true) }) {
                    Label("Export CSV", systemImage: "square.and.arrow.up")
                }
                .disabled(vm.queryRows.isEmpty)
                
                Button(action: vm.runSQL) {
                    Label("Run", systemImage: "play.fill")
                }
                .disabled(vm.isBusy)
            }
            .padding(.horizontal)
            
            TextEditor(text: $vm.sqlText)
                .font(.system(.body, design: .monospaced))
                .frame(height: 110)
                .padding(.horizontal)
            
            if !vm.queryColumns.isEmpty {
                ScrollView([.horizontal, .vertical]) {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 0) {
                            ForEach(vm.queryColumns, id: \.self) { col in
                                Text(col)
                                    .font(.caption.bold())
                                    .frame(width: 180, alignment: .leading)
                                    .padding(6)
                                    .background(Color(uiColor: .systemGray6))
                                    .border(Color(uiColor: .systemGray4), width: 0.5)
                            }
                        }
                        ForEach(vm.queryRows) { row in
                            HStack(spacing: 0) {
                                ForEach(vm.queryColumns, id: \.self) { col in
                                    Text(row.values[col] ?? "")
                                        .font(.system(.caption, design: .monospaced))
                                        .frame(width: 180, alignment: .leading)
                                        .padding(6)
                                        .border(Color(uiColor: .systemGray5), width: 0.5)
                                }
                            }
                        }
                    }
                    .padding(.horizontal)
                }
                .frame(height: 220)
            }
        }
        .padding(.vertical, 8)
        .background(Color(uiColor: .systemBackground))
    }
}
