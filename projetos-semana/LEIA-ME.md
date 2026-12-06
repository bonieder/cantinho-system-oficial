# Semana do Cantinho

Página de tarefas da semana do Cantinho do Boni (Bar, Cozinha, Salão e Administração geral), feita para usar no celular. A equipe marca o que fez e todo mundo vê na hora.

## Instalar no servidor

No terminal do servidor (painel da Hostinger), como root:

```
curl -fsSL https://raw.githubusercontent.com/bonieder/cantinho-system-oficial/projetos-semana/projetos-semana/instalar.sh | bash -s -- PIN
```

Troque `PIN` pelo PIN de 4 dígitos da liderança. O instalador:

1. acha o banco e a pasta do site;
2. pega o endereço da API e a chave anon que o sistema já usa;
3. salva um backup completo do banco em `/root`;
4. cria a tabela `projetos_tarefas` com a lista inicial;
5. coloca `projetos.html` ao lado do `index.html`.

Não altera o `index.html` nem outras tabelas e pode rodar de novo sem duplicar tarefas.

## Arquivos

- `projetos.html`: a página. Sem configuração ela abre em modo de prévia, com dados de exemplo.
- `projetos_semana.sql`: tabela, permissões, tempo real e lista inicial de tarefas.
- `instalar.sh`: o instalador.
