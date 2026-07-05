# Configuration Files

## Cấu trúc thư mục

```
config/
├── apache/           # Apache web server configs
│   ├── apache2.conf
│   ├── sites/
│   │   ├── 000-default.conf
│   │   └── 000-default-ssl.conf
│   └── conf/
│       └── other-vhosts-access-log.conf
├── php/              # PHP configs
│   ├── php.ini
│   └── pool.d/
│       └── www.conf
└── wordpress/        # WordPress-specific configs (future)
```

## Sử dụng

- **Development**: Copy `env.example` thành `.env` và chỉnh sửa
- **Production**: Cấu hình environment variables trong docker-compose
- **Backup**: Backup toàn bộ thư mục `config/` để lưu trữ cấu hình
