/// 本地统一索引库（SQLite）Schema 定义
///
/// 设计原则：
/// 1. 原始导入文件（SQLite/JSON/JSONL）严格只读，导入后写入本应用独立数据库；
/// 2. 所有业务表通过 account_id 实现多账号隔离；
/// 3. messages 通过 dedup_key 唯一约束支持增量导入与自动去重；
/// 4. 内置 FTS5 全文索引与 ai_analysis_cache 缓存表。
class AppDatabaseSchema {
  static const int currentVersion = 1;

  static const List<String> createTableStatements = [
    // 1. 账号表（多账号隔离）
    '''
    CREATE TABLE IF NOT EXISTS accounts (
      account_id TEXT PRIMARY KEY,
      wxid TEXT NOT NULL,
      display_name TEXT NOT NULL DEFAULT '',
      avatar_base64 TEXT,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL
    );
    ''',

    // 2. 导入任务记录表（只读源追踪、增量导入与失败重试）
    '''
    CREATE TABLE IF NOT EXISTS import_jobs (
      job_id TEXT PRIMARY KEY,
      account_id TEXT NOT NULL,
      source_path TEXT NOT NULL,
      source_format TEXT NOT NULL, -- sqlite / json / jsonl
      status TEXT NOT NULL,        -- pending / running / completed / failed / cancelled
      total_files INTEGER NOT NULL DEFAULT 0,
      processed_files INTEGER NOT NULL DEFAULT 0,
      imported_messages INTEGER NOT NULL DEFAULT 0,
      skipped_duplicates INTEGER NOT NULL DEFAULT 0,
      error_message TEXT,
      started_at INTEGER NOT NULL,
      finished_at INTEGER
    );
    ''',

    // 3. 联系人与头像表（严格按 account_id + wxid 绑定，防止头像错位）
    '''
    CREATE TABLE IF NOT EXISTS contacts (
      account_id TEXT NOT NULL,
      wxid TEXT NOT NULL,
      nickname TEXT NOT NULL DEFAULT '',
      remark TEXT NOT NULL DEFAULT '',
      display_name TEXT NOT NULL DEFAULT '',
      contact_type INTEGER NOT NULL DEFAULT 0, -- 0:私聊 1:群聊 2:公众号
      avatar_base64 TEXT,
      avatar_url TEXT,
      updated_at INTEGER NOT NULL,
      PRIMARY KEY (account_id, wxid)
    );
    ''',

    // 4. 会话表
    '''
    CREATE TABLE IF NOT EXISTS sessions (
      account_id TEXT NOT NULL,
      session_id TEXT NOT NULL,
      display_name TEXT NOT NULL DEFAULT '',
      session_type INTEGER NOT NULL DEFAULT 0, -- 0:私聊 1:群聊
      message_count INTEGER NOT NULL DEFAULT 0,
      first_timestamp INTEGER NOT NULL DEFAULT 0,
      last_timestamp INTEGER NOT NULL DEFAULT 0,
      PRIMARY KEY (account_id, session_id)
    );
    ''',

    // 5. 消息主表（增量去重 + 虚拟滚动与按日期跳转索引）
    '''
    CREATE TABLE IF NOT EXISTS messages (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      account_id TEXT NOT NULL,
      session_id TEXT NOT NULL,
      local_id INTEGER NOT NULL DEFAULT 0,
      dedup_key TEXT NOT NULL,
      create_time INTEGER NOT NULL,
      local_type INTEGER NOT NULL DEFAULT 1,
      is_send INTEGER, -- 1:我发送 0:对方发送 NULL:系统消息
      sender_wxid TEXT NOT NULL DEFAULT '',
      sender_display_name TEXT NOT NULL DEFAULT '',
      content TEXT NOT NULL DEFAULT '',
      raw_source TEXT NOT NULL DEFAULT '',
      UNIQUE (account_id, dedup_key)
    );
    ''',

    // 6. FTS5 全文检索索引表
    '''
    CREATE VIRTUAL TABLE IF NOT EXISTS messages_fts USING fts5(
      content,
      content='messages',
      content_rowid='id',
      tokenize='unicode61'
    );
    ''',

    // 7. 收藏的重要聊天片段表
    '''
    CREATE TABLE IF NOT EXISTS starred_messages (
      account_id TEXT NOT NULL,
      message_id INTEGER NOT NULL,
      note TEXT NOT NULL DEFAULT '',
      created_at INTEGER NOT NULL,
      PRIMARY KEY (account_id, message_id)
    );
    ''',

    // 8. AI 分析结果缓存表（按范围 + 数据哈希缓存，避免重复计费）
    '''
    CREATE TABLE IF NOT EXISTS ai_analysis_cache (
      cache_key TEXT PRIMARY KEY,
      account_id TEXT NOT NULL,
      scope_type TEXT NOT NULL,   -- month / friend / year / qa
      scope_id TEXT NOT NULL,
      model_name TEXT NOT NULL,
      prompt_version TEXT NOT NULL,
      input_hash TEXT NOT NULL,
      result_json TEXT NOT NULL,
      created_at INTEGER NOT NULL
    );
    ''',
  ];

  static const List<String> createIndexStatements = [
    'CREATE INDEX IF NOT EXISTS idx_messages_session_time ON messages(account_id, session_id, create_time);',
    'CREATE INDEX IF NOT EXISTS idx_messages_time ON messages(account_id, create_time);',
    'CREATE INDEX IF NOT EXISTS idx_messages_type ON messages(account_id, session_id, local_type);',
    'CREATE INDEX IF NOT EXISTS idx_ai_cache_scope ON ai_analysis_cache(account_id, scope_type, scope_id);',
  ];
}
