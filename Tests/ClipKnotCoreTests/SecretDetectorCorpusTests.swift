import Foundation
import Testing

@testable import ClipKnotCore

/// Ordinary lines of code, configuration and help text. None holds a literal password, so none
/// may be reported: a hit would park the whole clip.
private let javaScript = [
    "const hasPassword = !isEmpty(password)",
    "const hasToken = !!getToken()",
    "const token = e||t.getToken()",
    "const token=e&&t.token(n)",
    "token=n?n.getToken():null",
    "url = \"/x?token=\"+encodeURIComponent(token)",
    "const url = `/reset?token=${encodeURIComponent(token)}&user=${id}`",
    "const q = '?password=' + escape(pw)",
    "password: [Validators.minLength(8)]",
    "password: ['', [Validators.required, Validators.minLength(8)]],",
    "password: new FormControl('', Validators.required),",
    "token: this.authService.getToken(),",
    "Authorization: `Bearer ${localStorage.getItem('token')}`,",
    "headers: { Authorization: \"Bearer \" + token },",
    "const [password, setPassword] = useState('')",
    "const body = { password: passwordRef.current?.value }",
    "password: passwords[index]",
    "password: formData.get('password') as string,",
    "token: (await cookies()).get('token')?.value,",
    "secret: process.env.SESSION_SECRET || crypto.randomBytes(32).toString('hex'),",
    "const token = jwt.sign({ id: user.id }, secret)",
    "token=await this.tokenService.refresh(token2)",
    "passwordConfirm: z.string().min(8),",
    "password: yup.string().required('Password is required'),",
    "[token, setToken] = useState<string|null>(null)",
    "password: hashSync(password, 10),",
    "const passwordInput = document.querySelector('#password')",
    "token: tokenFromHeader(req.headers[\"authorization\"])",
    "apiKey: config.get<string>('apiKey'),",
    "credentials: 'same-origin',",
    "password: { type: String, required: true },",
    "token = typeof(window)!=='undefined'?window.token2:null",
    "if (password===passwordConfirmation) {",
    "const tokens = text.split(/\\s+/)",
]

private let goAndRust = [
    "Secret: []byte(os.Getenv(\"JWT_SECRET\")),",
    "secret := []byte(cfg.Secret)",
    "Password: os.Getenv(\"DB_PASSWORD\"),",
    "token := strings.TrimPrefix(header, \"Bearer \")",
    "password := flag.String(\"password\", \"\", \"database password\")",
    "token, err := s.store.Token(ctx, id)",
    "Password: aws.String(password),",
    "TokenSource: oauth2.StaticTokenSource(&oauth2.Token{AccessToken: tok}),",
    "tokenFunc: func(ctx)error{",
    "let token = iter.collect::<String>()",
    "let token = std::env::var(\"API_TOKEN\")?;",
    "let secret = SecretString::new(value.into());",
    "token: self.token.clone(),",
    "password: password.to_owned(),",
    "let password = rpassword::prompt_password(\"Password: \")?;",
    "secret: *secret_ref.lock().unwrap(),",
]

private let swiftAndCSharp = [
    "let password = passwordField.text!",
    "let token = try await keychain.read(\"token\")",
    "self.token = token ?? \"\"",
    "let secret = Data(base64Encoded: encodedSecret2)!",
    "password: String(cString: password),",
    "let url = \"postgres://\\(user):\\(pw)@host\"",
    "request.setValue(\"Bearer \\(token)\", forHTTPHeaderField: \"Authorization\")",
    "token: tokens.first(where: { $0.isValid }),",
    "var password = Console.ReadLine();",
    "string token = await GetTokenAsync(clientId);",
    "var secret = Environment.GetEnvironmentVariable(\"SECRET\");",
    "Password = txtPassword.Text,",
    "var token = new JwtSecurityTokenHandler().WriteToken(jwt);",
    "var token = Convert.ToInt32((long)value);",
    "builder.Password = Decrypt(settings.Password);",
    "var connection = $\"Server={host};Password={password};\";",
]

private let pythonAndRuby = [
    "password = getpass.getpass()",
    "token = os.environ.get(\"API_TOKEN\", \"\")",
    "secret_key = settings.SECRET_KEY",
    "token = response.json()[\"access_token\"]",
    "url = f\"postgresql://{user}:{password}@{host}/db\"",
    "\"mongodb://%s:%s@%s\" % (user, pw, host)",
    "cursor.execute(\"CREATE USER x IDENTIFIED BY %s\", (pw,))",
    "parser.add_argument(\"--password\", help=\"database password\")",
    "def login(username: str, password: str) -> Token:",
    "token = generate_token(user_id=user.id)",
    "password = params[:user][:password]",
    "url = \"postgres://app:#{pw}@db\"",
    "token = SecureRandom.hex(32)",
    "config.secret_key_base = ENV.fetch('SECRET_KEY_BASE')",
    "password = BCrypt::Password.create(params[:password])",
    "has_secure_password :recovery_password, validations: false",
]

private let shellAndConfiguration = [
    "export TOKEN=$(vault read -field=token secret/app)",
    "TOKEN=$(cat /run/secrets/token)",
    "PASSWORD=\"$1\"",
    "PASSWORD=${PASSWORD:-}",
    "read -rsp \"Password: \" PASSWORD",
    "echo \"password=$PASSWORD\" >> \"$GITHUB_ENV\"",
    "GOOGLE_APPLICATION_CREDENTIALS=${HOME}/.aws/credentials",
    "TOKEN_FILE=$XDG_RUNTIME_DIR/token",
    "mysql -u root -p\"$MYSQL_ROOT_PASSWORD\" db",
    "curl -u \"$USER:$TOKEN\" https://example.com",
    "docker run -p127.0.0.1:3306:3306 mysql",
    "docker run --name mysql -p127.0.0.1:3306:3306 -d mysql:8",
    "image: docker://alpine:3.19@sha256:0123456789abcdef",
    "uses: docker://ghcr.io/org/tool:1.2@sha256:0123456789abcdef",
    "url: jdbc:sqlserver://db.example.com:1433;databaseName=app;user=me@srv",
    "url=http://localhost:8080&email=someone@example.com",
    "password: ${{ secrets.DB_PASSWORD }}",
    "token: ${{ github.token }}",
    "password: !vault |",
    "passwordPolicy: \"min(8),upper(1)\"",
]

private let helpAndProse = [
    "Use the --password command-line option.",
    "You can pass --password interactively, then press Return.",
    "With --password authentication, which is the default, nothing else is needed.",
    "usage: tool [--user NAME] [--password PASSPHRASE]",
    "  --password PASSWORD    Password for the connection",
    "  -p, --password string   password for the registry",
    "Combine --password with --username.",
    "The --password option (deprecated) will be removed.",
    "Prefer --password-stdin over --password /run/secrets/db.",
    "--password ./secrets/db.txt is read once",
    "Never put --password on the command line!",
    "Run mysql -p and type the password at the prompt.",
    "The user is identified by the server.",
    "Password: (leave empty to keep the current one)",
    "Token: see section 4(b) of the manual.",
    "Secret: ask your administrator!",
]

/// Names and compositions that only begin like a placeholder.
private let namesAndReferences = [
    "password: passwordSha256,",
    "let token: nullableToken2?",
    "String password = passwordFromEnv2;",
    "secret: exampleSecretV2,",
    "token: noneToken!,",
    "password: password_hash2,",
    "PASSWORD=\"${PREFIX}-${SUFFIX}\"",
    "DB_PASSWORD=\"${DB_USER}:${DB_PASS}\"",
    "API_TOKEN=$TOKEN_ID.$TOKEN_SECRET",
    "token: <id>/<secret>",
    "mysql -p\"${PREFIX}-${SUFFIX}\" db",
]

private let moreCode = [
    "password = Column(String(128), nullable=False)",
    "password = models.CharField(max_length=128)",
    "$token = $request->bearerToken();",
    "$password = Hash::make($request->password);",
    "'password' => bcrypt($input['password']),",
    "password: ['', Validators.compose([Validators.required])],",
    "token = tokens[i++];",
    "password=(await prompt())!,",
    "secret := make([]byte, 32)",
    "var password []byte = []byte(\"\")",
    "key, token := parts[0], parts[1]",
    "token: jwt.decode(t, {complete: true}),",
    "password: (value) => value.length >= 8,",
    "if token==nil||len(token)==0{",
    "password: z.string().min(12, { message: 'too short' }),",
    "credentials: await getCredentials(),",
    "tokens: lexer.tokenize(source).filter(Boolean),",
    "secret: Buffer.from(raw,'base64').toString(),",
    "token:Math.random().toString(36).slice(2),",
    "authorization: `Basic ${btoa(`${user}:${pass}`)}`,",
    "var secret = Encoding.UTF8.GetBytes(key);",
    "password = hashlib.sha256(raw.encode()).hexdigest()",
]

private let commandsAndURLs = [
    "mysql -u root -p < dump.sql",
    "mysqldump -p --all-databases",
    "ssh -p 2222 host",
    "git log -p --stat",
    "curl -u \"$1:$2\" \"$3\"",
    "curl -u $USER:$(cat token) url",
    "docker login --password \"$(pass show registry)\"",
    "tool --password ~/secrets/db.txt",
    "tool --password ../secrets/db-password",
    "See https://example.com:8080/docs?mail=a@b.com",
    "url: http://localhost:3000;fallback@example",
    "url=https://api.example.com:443&user=me@example.com",
    "url=http://host:8080&email=someone@example.com",
    "\"http://localhost:3000|admin@example.com\"",
    "image: registry.example.com:5000/app@sha256:0123456789abcdef",
    "spring.datasource.url=jdbc:postgresql://localhost:5432/app?user=a@b",
    "DATABASE_URL=postgres://${DB_USER}:${DB_PASS}@${DB_HOST}/app",
    "DATABASE_URL=\"mysql://root:$PASSWORD@db/app\"",
    "contact: mailto:someone@example.com",
]

private let frameworks = [
    "const [token, setToken] = React.useState(() => localStorage.getItem('token'));",
    "<input type=\"password\" value={password} onChange={e => setPassword(e.target.value)} />",
    "<input matInput type=\"password\" formControlName=\"password\" [(ngModel)]=\"password\">",
    "password: [null, [Validators.required, this.passwordValidator.bind(this)]],",
    "token: select(selectAuthToken)(state),",
    "Authorization: `Token ${apiToken}`,",
    "password: password!.trim(),",
    "token: user?.token ?? \"\",",
    "secret: import.meta.env.VITE_SECRET as string,",
    "export const authToken = createSelector([selectAuth], (auth) => auth.token);",
    "password: expect.any(String),",
    "token: jest.fn().mockResolvedValue('abc'),",
    "type Props = { token?: string; secret: Buffer | null };",
    "password := r.FormValue(\"password\")",
    "token := fmt.Sprintf(\"Bearer %s\", t)",
    "if secret, ok = os.LookupEnv(\"APP_SECRET\"); !ok {",
    "Token: viper.GetString(\"token\"),",
    "let token = headers.get(AUTHORIZATION).and_then(|h| h.to_str().ok());",
    "@State private var password = \"\"",
    "SecureField(\"Password\", text: $password)",
    "guard let token = response[\"token\"] as? String else { return }",
    "let secret = SymmetricKey(size: .bits256)",
    "public string Password { get; set; } = string.Empty;",
    "password = serializers.CharField(write_only=True, min_length=8)",
    "token: str = Depends(oauth2_scheme),",
    "self.password = kwargs.pop(\"password\", None)",
    "password: params.fetch(:password),",
    "secret = Rails.application.credentials.dig(:aws, :secret_access_key)",
]

private let operations = [
    "kubectl create secret generic db --from-literal=password=\"$DB_PASSWORD\"",
    "TOKEN=`cat /var/run/secrets/token`",
    "export AWS_SECRET_ACCESS_KEY=$(aws configure get aws_secret_access_key)",
    "if [ -z \"$TOKEN\" ]; then echo \"TOKEN is not set\"; exit 1; fi",
    "psql \"postgresql://$PGUSER@$PGHOST:5432/app\"",
    "git remote add origin https://github.com:443/org/repo.git",
    "- name: DB_PASSWORD",
    "      valueFrom: { secretKeyRef: { name: db, key: password } }",
    "  token: !Ref TokenParameter",
    "password: '{{ vault_db_password }}'",
    "secret_key_base: <%= ENV[\"SECRET_KEY_BASE\"] %>",
    "credentials: ${{ secrets.AZURE_CREDENTIALS }}",
    "  --token string      Bearer token for authentication",
    "  --password-file path   read the password from a file",
    "Enter the token (found under Settings > Access Tokens).",
    "The password must not contain spaces or the user name.",
]

/// Lines close to the forms recognised by position.
private let nearPositions = [
    "curl -s -u \"${USER}:${TOKEN}\" \"$URL\"",
    "curl --user \"$(whoami):$(cat token)\" url",
    "curl -u \"%s:%s\" url",
    "curl_cmd = f\"curl -u {user}:{password} {url}\"",
    "const cmd = `curl -u ${user}:${token} ${url}`;",
    "const dsn = `postgres://${user}:${password}@${host}:5432/${db}`;",
    "dsn := \"postgres://\" + user + \":\" + pw + \"@\" + host",
    "var cs = $\"amqp://{user}:{password}@{host}\";",
    "DATABASE_URL: postgres://$(DB_USER):$(DB_PASSWORD)@db:5432/app",
    "url: redis://:{{ redis_password }}@redis:6379",
    "- https://user:****@example.com/repo.git",
    "see: http://localhost:8080|http://admin@example.com",
    "href=\"http://example.com:80;jsessionid=abc@def\"",
    "mysql -h \"$HOST\" -u \"$USER\" -p\"${PASS}\" -e 'show tables'",
    "mysql -uroot -p`cat /run/secrets/pw` db",
    "args := []string{\"mysql\", \"-p\" + password}",
    "cmd = \"sshpass -p '%s' ssh %s\" % (pw, host)",
    "sql = f\"ALTER USER {name} IDENTIFIED BY '{password}'\"",
    "sql = `CREATE USER ${name} IDENTIFIED BY '${password}'`",
    "IDENTIFIED BY ?",
    "tool login --password \"$PASSWORD\" --user admin",
    "tool login --password=\"$PASSWORD\"",
    "az login --service-principal --password $AZURE_CLIENT_SECRET",
    "opts.on(\"--password PASSWORD\", \"Database password\")",
    "flags.String(\"--password \", \"\", usage)",
    "\"--password\", password,",
    "options: --password, --username, --host",
    "Pass `--password` interactively.",
    "(see --password/--token)",
]

private let markupAndMembers = [
    "<p>Password: <strong>required</strong></p>",
    "<p>Token: <span>{token}</span></p>",
    "<li>Secret: <code>JWT_SECRET2</code></li>",
    "<p>Password: <em>very important</em></p>",
    "<dd>Token: <b>none</b>.</dd>",
    "<label>Password: <a href=\"/reset\">reset it</a></label>",
    "<td>Password:</td><td><input type=\"password\"></td>",
    "password: passwords[0],",
    "token = parts[1].token",
]

/// Docker Compose and Makefiles write `$$` for a `$` the shell reads later.
private let escapedReferences = [
    "mysqladmin ping -p$$MYSQL_ROOT_PASSWORD",
    "test: mysqladmin ping -h localhost -p\"$$MYSQL_ROOT_PASSWORD\"",
    "curl -u elastic:$${ELASTIC_PASSWORD} http://localhost:9200",
    "curl -u \"elastic:$$ELASTIC_PASSWORD\" http://localhost:9200",
    "DATABASE_URL=postgres://app:$${DB_PASS}@db",
    "redis-cli -u redis://:$$REDIS_PASSWORD@cache",
    "sshpass -p $${SSH_PASS} ssh host",
    "PASSWORD=$$DB_PASSWORD",
    "PASSWORD=$${DB_USER}:$${DB_PASS}",
]

private let formatPlaceholdersInPhrases = [
    "\"password_length\": \"Mindestens %d Zeichen\"",
    "\"passwordHint\" = \"At least %1$s characters\";",
    "PASSWORD_PROMPT=\"Password for $DB_USER: \"",
    "Authorization: \"ApiKey $API_KEY\"",
    "\"password_prompt\": \"Password for %(user)s:\"",
    "\"token_expired\": \"Token expires in {0} days\"",
    "\"passwordFor\" = \"Password for %@:\";",
    "password_label: \"Password for {{ user }} ({name})\"",
    "SECRET_MESSAGE=\"Using ${SECRET_NAME}, from $$NAMESPACE.\"",
]

private let variablePorts = [
    "docker run -d --name mysql -p\"${DB_PORT}:3306\" mysql:8",
    "docker run -d --name mysql -p$PORT:3306 mysql:8",
    "docker run --name mysql -p3306:${CONTAINER_PORT} mysql:8",
    "docker run --name mariadb -p\"127.0.0.1:${DB_PORT:-3306}:3306\" mariadb",
    "docker run --name mysql -p$$DB_PORT:3306/tcp mysql",
]

private let ordinaryLines = [
    javaScript, goAndRust, swiftAndCSharp, pythonAndRuby, shellAndConfiguration, helpAndProse,
    namesAndReferences, moreCode, commandsAndURLs, frameworks, operations, nearPositions,
    markupAndMembers, escapedReferences, formatPlaceholdersInPhrases, variablePorts,
].flatMap { $0 }

@Suite struct SecretDetectorCorpusTests {
    @Test(arguments: ordinaryLines)
    func ordinaryLinesHoldNoSecret(line: String) {
        let values = SecretDetector().detect(in: line).map { String(line[$0.range]) }

        #expect(values == [])
    }
}
