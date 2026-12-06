-- Projetos da Semana (Cantinho do Boni)
-- Tabela usada pela página projetos.html. O instalar.sh roda este arquivo;
-- pode rodar de novo sem duplicar nada.

begin;

-- Papéis do PostgREST (em alguns servidores só existe o anon)
do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
end $$;

create table if not exists public.projetos_tarefas (
  id            uuid primary key default gen_random_uuid(),
  setor         text not null check (setor in ('bar','cozinha','salao','gerencia')),
  categoria     text not null default 'Manutenção',
  tarefa        text not null,
  prazo         text not null default 'seg',
  horario       text,
  responsavel   text,
  prioridade    text not null default 'media' check (prioridade in ('alta','media','baixa')),
  status        text not null default 'a_fazer' check (status in ('a_fazer','fazendo','feito','travado')),
  obs           text,
  itens         jsonb,
  itens_ok      jsonb not null default '[]'::jsonb,
  feito_por     text,
  ordem         int  not null default 0,
  criado_em     timestamptz not null default now(),
  atualizado_em timestamptz not null default now()
);

-- Dias de segunda a domingo e horário opcional (ex.: 10h, 17h)
alter table public.projetos_tarefas add column if not exists horario text;
-- Itens para conferir dentro da tarefa (ex.: papel toalha, sabonete)
alter table public.projetos_tarefas add column if not exists itens jsonb;
alter table public.projetos_tarefas add column if not exists itens_ok jsonb not null default '[]'::jsonb;
alter table public.projetos_tarefas drop constraint if exists projetos_tarefas_prazo_check;
alter table public.projetos_tarefas add constraint projetos_tarefas_prazo_check
  check (prazo in ('seg','ter','qua','qui','sex','sab','dom'));

-- atualizado_em sempre com a hora do servidor
create or replace function public.projetos_tarefas_touch() returns trigger
language plpgsql as $$
begin
  new.atualizado_em := now();
  return new;
end $$;

drop trigger if exists trg_projetos_tarefas_touch on public.projetos_tarefas;
create trigger trg_projetos_tarefas_touch
  before update on public.projetos_tarefas
  for each row execute function public.projetos_tarefas_touch();

-- RLS: o sistema ainda roda como anon (login pendente). Políticas abertas para anon,
-- prontas para trocar por regras por cargo quando o JWT entrar.
alter table public.projetos_tarefas enable row level security;

drop policy if exists projetos_tarefas_select on public.projetos_tarefas;
drop policy if exists projetos_tarefas_insert on public.projetos_tarefas;
drop policy if exists projetos_tarefas_update on public.projetos_tarefas;
drop policy if exists projetos_tarefas_delete on public.projetos_tarefas;
create policy projetos_tarefas_select on public.projetos_tarefas for select to anon, authenticated using (true);
create policy projetos_tarefas_insert on public.projetos_tarefas for insert to anon, authenticated with check (true);
create policy projetos_tarefas_update on public.projetos_tarefas for update to anon, authenticated using (true) with check (true);
create policy projetos_tarefas_delete on public.projetos_tarefas for delete to anon, authenticated using (true);

grant select, insert, update, delete on public.projetos_tarefas to anon, authenticated;

-- Realtime: manda a linha inteira nas mudanças e entra na publication do Realtime.
-- Se o Realtime de vocês usa outra publication, troque o nome supabase_realtime.
alter table public.projetos_tarefas replica identity full;
do $$
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    create publication supabase_realtime;
  end if;
  begin
    alter publication supabase_realtime add table public.projetos_tarefas;
  exception when duplicate_object then null;
  end;
end $$;

-- Lista inicial (só entra se a tabela estiver vazia)
insert into public.projetos_tarefas (setor, categoria, tarefa, prazo, responsavel, horario, itens, prioridade, ordem)
select v.* from (values
  ('bar','Manutenção','Chopeira: pressão do CO₂, limpeza das linhas e dos bicos','ter','Duarte','10h',null,'alta',1),
  ('bar','Manutenção','Temperatura da câmara fria e do freezer de cerveja','seg','Chefe de bar do dia',null,null,'alta',2),
  ('bar','Manutenção','Máquina de gelo, liquidificadores e coqueteleiras funcionando','ter','Caique',null,null,'media',3),
  ('bar','Estoque','Contagem do estoque quente (fundos), da câmara fria e do freezer','seg','Duarte',null,null,'alta',4),
  ('bar','Estoque','Conferir o recebimento dos pedidos (quantidade e validade)','qui','Duarte',null,null,'alta',5),
  ('bar','Estoque','Passar cerveja para a câmara fria e abastecer o freezer para o fim de semana','qui','Auxiliares de bar',null,null,'alta',6),
  ('bar','Pedidos','Pedido de bebidas (cerveja, destilados, refrigerante, água) com base na contagem','seg','Duarte',null,null,'alta',7),
  ('bar','Pedidos','Pedido de barris de chopp para sexta a domingo','ter','Duarte',null,null,'alta',8),
  ('bar','Pedidos','Gelo: conferir o estoque e decidir se precisa comprar mais','sex','Caique','15h',null,'alta',9),
  ('bar','Pedidos','Frutas e insumos de drinks (limão, hortelã, açúcar)','qui','Caique',null,null,'media',10),
  ('bar','Produção','Preparar xaropes e pré-mix dos drinks','qui','Caique',null,null,'media',11),
  ('bar','Limpeza','Lavagem pesada do bar: prateleiras, piso e ralos','qua','Auxiliares de bar',null,null,'alta',12),
  ('bar','Equipe/Folgas','Escala do fim de semana: Duarte e Caique juntos na sexta e no sábado à noite','qua','Duarte',null,null,'alta',13),
  ('cozinha','Manutenção','Temperatura das câmaras (congelada e resfriada)','seg','Chef do dia',null,null,'alta',14),
  ('cozinha','Manutenção','Fogões, chapa, fritadeiras e churrasqueira: revisar bocas e acendimento','ter','Kartinele',null,null,'media',15),
  ('cozinha','Manutenção','Gás: conferir o nível e o reserva','ter','Kartinele',null,null,'alta',16),
  ('cozinha','Manutenção','Exaustor e coifa limpos e funcionando','qua','Kartinele',null,null,'media',17),
  ('cozinha','Manutenção','Checagem do óleo das fritadeiras','qui','Emerson',null,null,'media',18),
  ('cozinha','Estoque','Contagem do armazém e das câmaras','seg','Kartinele',null,null,'alta',19),
  ('cozinha','Estoque','Conferir validades das etiquetas Suflex e descartar vencidos','seg','Kartinele',null,null,'media',20),
  ('cozinha','Estoque','Conferir o recebimento (peso, quantidade e validade)','qui','Kartinele',null,null,'alta',21),
  ('cozinha','Pedidos','Pedido de carnes (churrasco e porções) para o fim de semana','seg','Kartinele',null,null,'alta',22),
  ('cozinha','Pedidos','Secos e descartáveis, incluindo embalagens do delivery','ter','Kartinele',null,null,'media',23),
  ('cozinha','Pedidos','Hortifrúti para chegar na quinta','qua','Kartinele',null,null,'alta',24),
  ('cozinha','Produção','Porcionar as carnes que chegaram na terça (com etiqueta Suflex)','qua','Kartinele',null,null,'alta',25),
  ('cozinha','Limpeza','Limpeza das câmaras (congelada e resfriada) e da cozinha','seg','Equipe da cozinha',null,null,'media',26),
  ('salao','Manutenção','Mesas e cadeiras: consertar ou trocar as bambas e quebradas','seg','Júnior (maître)',null,null,'media',27),
  ('salao','Manutenção','Iluminação, ventiladores e ar-condicionado','seg','Júnior (maître)',null,null,'media',28),
  ('salao','Manutenção','Manutenção dos banheiros','ter','Juan',null,'["Descargas", "Torneiras", "Trincos", "Secador de mãos"]'::jsonb,'alta',29),
  ('salao','Manutenção','Brinquedoteca: brinquedos, vidro e limpeza','qua','Juan',null,null,'media',30),
  ('salao','Pedidos','Conferir e repor papel, sabonete e guardanapos','seg','Juan',null,'["Papel higiênico", "Papel toalha", "Sabonete", "Guardanapos"]'::jsonb,'alta',31),
  ('salao','Pedidos','Comandas e bobinas da impressora','qua','Júnior (maître)',null,null,'media',32),
  ('salao','Limpeza','Limpeza pesada do salão (vidros, chão e cadeiras)','qui','Auxiliar de limpeza',null,null,'media',33),
  ('salao','Reservas','Confirmar as reservas e aniversários do dia e montar o mapa de mesas','seg','Maître do dia',null,null,'alta',34),
  ('salao','Equipe/Folgas','Escala dos garçons: equipe completa de sexta a domingo à noite; cumim não folga no fim de semana','qua','Júnior (maître)',null,null,'alta',35),
  ('gerencia','Manutenção','Manutenção predial: quadro de energia, fachada, câmeras e internet','ter','Vander',null,null,'media',36),
  ('gerencia','Pedidos','Conferir e aprovar os pedidos do bar e da cozinha','ter','Vander',null,null,'alta',37),
  ('gerencia','Financeiro','Pagar os boletos dos fornecedores da semana','qua','Bonieques',null,null,'alta',38),
  ('gerencia','Financeiro','Separar troco para sexta, sábado e domingo','qui','Ruthe',null,null,'alta',39),
  ('gerencia','Financeiro','Maquininhas: carga, bobina e conexão testadas','qui','Ruthe',null,null,'alta',40),
  ('gerencia','Equipe/Folgas','Revisar a escala geral: poucos líderes de folga no mesmo dia e nenhuma área descoberta','qua','Vander',null,null,'alta',41),
  ('gerencia','Equipe/Folgas','Reunião rápida com os líderes: o que ficou pendente na semana','qui','Vander',null,null,'media',42),
  ('salao','Manutenção','Manutenção do bueiro','seg',null,null,null,'alta',43),
  ('salao','Manutenção','Manutenção do bueiro','qua',null,null,null,'alta',44),
  ('salao','Manutenção','Manutenção do bueiro','sex',null,null,null,'alta',45),
  ('salao','Manutenção','Conferência do bueiro','sab',null,'17h',null,'alta',46),
  ('bar','Manutenção','Chopeira: pressão do CO₂, limpeza das linhas e dos bicos','qui','Duarte','10h',null,'alta',47),
  ('bar','Manutenção','Chopeira: pressão do CO₂, limpeza das linhas e dos bicos','sex','Duarte','10h',null,'alta',48),
  ('bar','Manutenção','Temperatura da câmara fria e do freezer de cerveja','ter','Chefe de bar do dia',null,null,'alta',49),
  ('cozinha','Manutenção','Temperatura das câmaras (congelada e resfriada)','ter','Chef do dia',null,null,'alta',50),
  ('bar','Manutenção','Temperatura da câmara fria e do freezer de cerveja','qua','Chefe de bar do dia',null,null,'alta',51),
  ('cozinha','Manutenção','Temperatura das câmaras (congelada e resfriada)','qua','Chef do dia',null,null,'alta',52),
  ('bar','Manutenção','Temperatura da câmara fria e do freezer de cerveja','qui','Chefe de bar do dia',null,null,'alta',53),
  ('cozinha','Manutenção','Temperatura das câmaras (congelada e resfriada)','qui','Chef do dia',null,null,'alta',54),
  ('bar','Manutenção','Temperatura da câmara fria e do freezer de cerveja','sex','Chefe de bar do dia',null,null,'alta',55),
  ('cozinha','Manutenção','Temperatura das câmaras (congelada e resfriada)','sex','Chef do dia',null,null,'alta',56),
  ('bar','Manutenção','Temperatura da câmara fria e do freezer de cerveja','sab','Chefe de bar do dia',null,null,'alta',57),
  ('cozinha','Manutenção','Temperatura das câmaras (congelada e resfriada)','sab','Chef do dia',null,null,'alta',58),
  ('bar','Manutenção','Temperatura da câmara fria e do freezer de cerveja','dom','Chefe de bar do dia',null,null,'alta',59),
  ('cozinha','Manutenção','Temperatura das câmaras (congelada e resfriada)','dom','Chef do dia',null,null,'alta',60),
  ('salao','Limpeza','Limpar todas as mesas do salão','seg','Garçons','16h',null,'alta',61),
  ('salao','Limpeza','Limpar todas as mesas do salão','ter','Garçons','16h',null,'alta',62),
  ('salao','Limpeza','Limpar todas as mesas do salão','qua','Garçons','16h',null,'alta',63),
  ('salao','Limpeza','Limpar todas as mesas do salão','qui','Garçons','16h',null,'alta',64),
  ('salao','Limpeza','Limpar todas as mesas do salão','sex','Garçons','16h',null,'alta',65),
  ('salao','Limpeza','Limpar todas as mesas do salão','sab','Garçons','16h',null,'alta',66),
  ('salao','Limpeza','Limpar todas as mesas do salão','dom','Garçons','16h',null,'alta',67),
  ('bar','Pedidos','Coca-Cola 1 litro: conferir o estoque e decidir se precisa comprar','qua','Chefe de bar do dia',null,null,'media',68),
  ('bar','Pedidos','Coca-Cola 1 litro: conferir o estoque e decidir se precisa comprar','sex','Chefe de bar do dia',null,null,'media',69),
  ('salao','Limpeza','Lavar os banheiros feminino e masculino','seg','Auxiliar de limpeza',null,null,'alta',70),
  ('salao','Limpeza','Lavar os banheiros feminino e masculino','ter','Auxiliar de limpeza',null,null,'alta',71),
  ('salao','Limpeza','Lavar os banheiros feminino e masculino','qua','Auxiliar de limpeza',null,null,'alta',72),
  ('salao','Limpeza','Lavar os banheiros feminino e masculino','qui','Auxiliar de limpeza',null,null,'alta',73),
  ('salao','Limpeza','Lavar os banheiros feminino e masculino','sex','Auxiliar de limpeza',null,null,'alta',74),
  ('salao','Limpeza','Lavar os banheiros feminino e masculino','sab','Auxiliar de limpeza',null,null,'alta',75),
  ('salao','Limpeza','Lavar os banheiros feminino e masculino','dom','Auxiliar de limpeza',null,null,'alta',76),
  ('salao','Limpeza','Limpeza do banheiro dos funcionários','seg','Auxiliar de limpeza',null,null,'media',77),
  ('salao','Limpeza','Limpeza do banheiro dos funcionários','ter','Auxiliar de limpeza',null,null,'media',78),
  ('salao','Limpeza','Limpeza do banheiro dos funcionários','qua','Auxiliar de limpeza',null,null,'media',79),
  ('salao','Limpeza','Limpeza do banheiro dos funcionários','qui','Auxiliar de limpeza',null,null,'media',80),
  ('salao','Limpeza','Limpeza do banheiro dos funcionários','sex','Auxiliar de limpeza',null,null,'media',81),
  ('salao','Limpeza','Limpeza do banheiro dos funcionários','sab','Auxiliar de limpeza',null,null,'media',82),
  ('salao','Limpeza','Limpeza do banheiro dos funcionários','dom','Auxiliar de limpeza',null,null,'media',83),
  ('gerencia','Limpeza','Limpeza e organização do escritório','seg','Auxiliar de limpeza',null,null,'media',84),
  ('gerencia','Limpeza','Limpeza e organização do escritório','ter','Auxiliar de limpeza',null,null,'media',85),
  ('gerencia','Limpeza','Limpeza e organização do escritório','qua','Auxiliar de limpeza',null,null,'media',86),
  ('gerencia','Limpeza','Limpeza e organização do escritório','qui','Auxiliar de limpeza',null,null,'media',87),
  ('gerencia','Limpeza','Limpeza e organização do escritório','sex','Auxiliar de limpeza',null,null,'media',88),
  ('gerencia','Limpeza','Limpeza e organização do escritório','sab','Auxiliar de limpeza',null,null,'media',89),
  ('gerencia','Limpeza','Limpeza e organização do escritório','dom','Auxiliar de limpeza',null,null,'media',90),
  ('cozinha','Produção','Molhos e mise en place do fim de semana (com etiqueta Suflex)','qui','Kartinele',null,null,'alta',91),
  ('cozinha','Estoque','Receber e conferir as carnes (peso, quantidade e validade)','ter','Kartinele',null,null,'alta',92),
  ('salao','Pedidos','Conferir e repor papel, sabonete e guardanapos','qua','Juan',null,'["Papel higiênico", "Papel toalha", "Sabonete", "Guardanapos"]'::jsonb,'alta',93),
  ('salao','Pedidos','Conferir e repor papel, sabonete e guardanapos','sex','Juan',null,'["Papel higiênico", "Papel toalha", "Sabonete", "Guardanapos"]'::jsonb,'alta',94),
  ('salao','Reservas','Confirmar as reservas e aniversários do dia e montar o mapa de mesas','ter','Maître do dia',null,null,'alta',95),
  ('salao','Reservas','Confirmar as reservas e aniversários do dia e montar o mapa de mesas','qua','Maître do dia',null,null,'alta',96),
  ('salao','Reservas','Confirmar as reservas e aniversários do dia e montar o mapa de mesas','qui','Maître do dia',null,null,'alta',97),
  ('salao','Reservas','Confirmar as reservas e aniversários do dia e montar o mapa de mesas','sex','Maître do dia',null,null,'alta',98),
  ('salao','Reservas','Confirmar as reservas e aniversários do dia e montar o mapa de mesas','sab','Maître do dia',null,null,'alta',99),
  ('salao','Reservas','Confirmar as reservas e aniversários do dia e montar o mapa de mesas','dom','Maître do dia',null,null,'alta',100),
  ('gerencia','RH','Enviar no grupo os relatórios de RH da semana (de sábado a sexta)','sex','Vander ou Juan',null,null,'alta',101)
) as v(setor, categoria, tarefa, prazo, responsavel, horario, itens, prioridade, ordem)
where not exists (select 1 from public.projetos_tarefas);

commit;

-- PostgREST passa a enxergar a tabela nova
notify pgrst, 'reload schema';
