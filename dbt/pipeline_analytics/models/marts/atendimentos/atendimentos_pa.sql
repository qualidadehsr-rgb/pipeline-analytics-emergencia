with atendimentos as (
    select
        ar.* except(
            CD_PACIENTE, IDADE, SEXO, CEP, CIDADE, UF, CONVENIO, SERVICO,
            COR_CLASSIF, PRESTADOR, ESPECIALIDADE, CID, MOTIVO_ALTA,
            DT_ATENDIMENTO, DT_HR_TOTEM_RECEP, DT_HR_CLASSIF_RISCO,
            INI_ATD_MEDICO, FIM_ATD_MEDICO, DT_HR_ALTA
        ),
        coalesce(safe_cast(cc.CD_PACIENTE_corrigido as INT64), ar.CD_PACIENTE) as CD_PACIENTE,
        coalesce(safe_cast(cc.IDADE_corrigido as INT64), ar.IDADE) as IDADE,
        coalesce(cc.SEXO_corrigido, ar.SEXO) as SEXO,
        coalesce(cc.CEP_corrigido, ar.CEP) as CEP,
        coalesce(cc.CIDADE_corrigido, ar.CIDADE) as CIDADE,
        coalesce(cc.UF_corrigido, ar.UF) as UF,
        coalesce(cc.CONVENIO_corrigido, ar.CONVENIO) as CONVENIO,
        coalesce(cc.SERVICO_corrigido, ar.SERVICO) as SERVICO,
        coalesce(cc.COR_CLASSIF_corrigido, ar.COR_CLASSIF) as COR_CLASSIF,
        coalesce(cc.PRESTADOR_corrigido, ar.PRESTADOR) as PRESTADOR,
        coalesce(cc.ESPECIALIDADE_corrigido, ar.ESPECIALIDADE) as ESPECIALIDADE,
        coalesce(cc.CID_corrigido, ar.CID) as CID,
        coalesce(cc.MOTIVO_ALTA_corrigido, ar.MOTIVO_ALTA) as MOTIVO_ALTA,
        coalesce(safe_cast(cc.DT_ATENDIMENTO_corrigido as DATE), ar.DT_ATENDIMENTO) as DT_ATENDIMENTO,
        coalesce(safe.parse_datetime('%d/%m/%Y %H:%M:%S', cc.DT_HR_TOTEM_RECEP_corrigido), ar.DT_HR_TOTEM_RECEP) as DT_HR_TOTEM_RECEP,
        coalesce(safe.parse_datetime('%d/%m/%Y %H:%M:%S', cc.DT_HR_CLASSIF_RISCO_corrigido), ar.DT_HR_CLASSIF_RISCO) as DT_HR_CLASSIF_RISCO,
        coalesce(safe.parse_datetime('%d/%m/%Y %H:%M:%S', cc.INI_ATD_MEDICO_corrigido), ar.INI_ATD_MEDICO) as INI_ATD_MEDICO,
        coalesce(safe.parse_datetime('%d/%m/%Y %H:%M:%S', cc.FIM_ATD_MEDICO_corrigido), ar.FIM_ATD_MEDICO) as FIM_ATD_MEDICO,
        coalesce(safe.parse_datetime('%d/%m/%Y %H:%M:%S', cc.DT_HR_ALTA_corrigido), ar.DT_HR_ALTA) as DT_HR_ALTA,
        cc.flag_prevalece
    from {{ref('stg_atendimentos')}} as ar
    left join {{ ref('int_curadoria_correcoes') }} as cc
    on ar.CD_ATENDIMENTO = cc.nr_atendimento
),

internacoes as (
    select * from {{ref('stg_internacoes')}}
),

movimentacoes as (
    select * from {{ref('stg_movimentacoes')}}
),

leitos as (
    select * from {{ref('dim_leitos')}}
),

ultima_movimentacao as(
    select *,
        row_number() over(
            partition by Atendimento
            order by Hora desc
        ) as ranking
    from movimentacoes
    qualify ranking = 1
),

movimentacao_enriquecida as(
    select
        u.* except(UNIDADE),
        l.Unidade
    from ultima_movimentacao as u
    left join leitos as l
    on u.destino = l.leito
),

internacao_leito_certo as (
    select
    i.ATENDIMENTO,
    i.COD_PACIENTE,
    i.ORIGEM_ATEND,
    i.DT_HR_ATENDIMENTO,
    coalesce(m.Destino, i.LEITO) as LEITO,
    coalesce(m.Unidade, i.UNIDADE) as UNIDADE,
    l.Tipo
    from internacoes as i
    left join movimentacao_enriquecida as m
    on i.ATENDIMENTO = m.Atendimento
    left join leitos as l
    on coalesce(m.Destino, i.LEITO) = l.leito
),

ultimo_atendimento as (
    select *,
    row_number() over(
        partition by CD_PACIENTE, DT_ATENDIMENTO
        order by DT_HR_TOTEM_RECEP desc
    ) as ranking
    from atendimentos
    qualify ranking = 1
),

atendimento_com_internacoes as(
    select
    u.CD_ATENDIMENTO,
    lc.ATENDIMENTO,
    lc.ORIGEM_ATEND,
    lc.LEITO as Destino,
    lc.UNIDADE as Unidade,
    lc.Tipo,
    lc.DT_HR_ATENDIMENTO,
    u.DT_HR_TOTEM_RECEP
    from ultimo_atendimento as u
    left join internacao_leito_certo as lc
    on u.CD_PACIENTE = lc.COD_PACIENTE
    and date(lc.DT_HR_ATENDIMENTO) between date(u.DT_ATENDIMENTO)
    and date_add(date(u.DT_ATENDIMENTO), interval 1 day)
    and lc.ORIGEM_ATEND in ('EMERGENCIA ADULTO', 'EMERGENCIA INFANTIL')
    qualify row_number() over(
        partition by lc.ATENDIMENTO
        order by timestamp_diff(lc.DT_HR_ATENDIMENTO, u.DT_HR_TOTEM_RECEP, minute) asc
    ) = 1
),

atendimento_com_internacoes_unico as(
    select *
        except(DT_HR_ATENDIMENTO, DT_HR_TOTEM_RECEP)
    from atendimento_com_internacoes
    qualify row_number() over(
        partition by CD_ATENDIMENTO
        order by timestamp_diff(DT_HR_ATENDIMENTO, DT_HR_TOTEM_RECEP, minute) asc
    ) = 1
),

possivel_conversao as(
    select
    u.CD_ATENDIMENTO,
    lc.ATENDIMENTO,
    lc.ORIGEM_ATEND,
    lc.LEITO as Destino,
    lc.UNIDADE as Unidade,
    lc.Tipo,
    lc.DT_HR_ATENDIMENTO,
    u.DT_HR_TOTEM_RECEP
    from ultimo_atendimento as u
    left join internacao_leito_certo as lc
    on u.CD_PACIENTE = lc.COD_PACIENTE
    and date(lc.DT_HR_ATENDIMENTO) between date(u.DT_ATENDIMENTO)
    and date_add(date(u.DT_ATENDIMENTO), interval 1 day)
    and lc.ORIGEM_ATEND not in ('EMERGENCIA ADULTO', 'EMERGENCIA INFANTIL')
    where lc.ATENDIMENTO is not null
    qualify row_number() over(
        partition by lc.ATENDIMENTO
        order by timestamp_diff(lc.DT_HR_ATENDIMENTO, u.DT_HR_TOTEM_RECEP, minute) asc
    ) = 1
),

possivel_conversao_unico as (
    select * except(DT_HR_ATENDIMENTO, DT_HR_TOTEM_RECEP)
    from possivel_conversao
    qualify row_number() over(
        partition by CD_ATENDIMENTO
        order by timestamp_diff(DT_HR_ATENDIMENTO, DT_HR_TOTEM_RECEP, minute) asc
    ) = 1
),

retorno_48h as(
    select distinct a1.CD_ATENDIMENTO
    from atendimentos as a1
    inner join atendimentos as a2
    on a1.CD_PACIENTE = a2.CD_PACIENTE
    and a1.CID = a2.CID
    and a2.DT_ATENDIMENTO > a1.DT_ATENDIMENTO
    and a2.DT_ATENDIMENTO <= date_add(a1.DT_ATENDIMENTO, interval 2 day)
    and a1.CD_ATENDIMENTO != a2.CD_ATENDIMENTO
    and a1.CID != '-'
),

conversao_curada_unica as(
    select *
    from {{ source('curadoria', 'curadoria_conversao') }}
    qualify row_number() over(
        partition by CD_ATENDIMENTO order by decidido_em desc
    ) = 1
),

base as (
    select
       a.CD_ATENDIMENTO as atend_PA,
       a.CD_PACIENTE,
       a.IDADE,
       case
        when a.SEXO is null then 'Não informado'
        when a.SEXO = '' then 'Não informado'
        else a.SEXO
       end as Sexo,
       a.CEP,
       a.CIDADE,
       a.UF,
       a.CONVENIO,
       case
        when a.SERVICO = 'ORTOPEDIA/TRAUMATOLOGIA' then 'ORTOPEDIA'
        else a.SERVICO
        end as SERVICO,
       case
        when a.COR_CLASSIF is null then 'SEM CLASSIFICAÇÃO'
        when a.COR_CLASSIF = '' then 'SEM CLASSIFICAÇÃO'
        else a.COR_CLASSIF
       end as COR_CLASSIF,
       a.PRESTADOR,
       a.ESPECIALIDADE,
       a.CID,
       case
        when a.CID = '-' then 'NÃO INFORMADO'
        else split(a.CID, ' - ')[offset(0)]
       end as cod_cid,
       case
        when a.MOTIVO_ALTA is null then 'NÃO INFORMADO'
        when a.MOTIVO_ALTA = '' then 'NÃO INFORMADO'
        when a.MOTIVO_ALTA = 'INTERNACAO EM UTI' then 'INTER. UTI'
        when a.MOTIVO_ALTA = 'INTERNACAO EM APARTAMENTO' then 'INTER. APTO'
        when a.MOTIVO_ALTA = 'TRANSFERIDO PARA OUTRO SERVICO' then 'TRANSF. SERVIÇO'
        when a.MOTIVO_ALTA = 'ENCAMINHADO PARA OUTRO ESPECIALISTA' then 'ENC. ESPECIALISTA'
        when a.MOTIVO_ALTA = 'RECUSA DE TRATAMENTO' then 'RECUSA TRATAMENTO'
        else a.MOTIVO_ALTA
       end as MOTIVO_ALTA, 
       a.DT_ATENDIMENTO,
       a.DT_HR_TOTEM_RECEP,
       a.CHAMADA_CLASSIFICACAO,
       a.INICIO_CLASSIFICACAO,
       a.DT_HR_CLASSIF_RISCO,
       a.CHAMADA_CAD_RECEP,
       a.DH_CADASTRO_RECEPCAO,
       a.FIM_CAD_RECEP,
       a.DH_ATEND_MEDICO,
       a.INI_ATD_MEDICO,
       a.FIM_ATD_MEDICO,
       a.DT_HR_ALTA,
       coalesce(ai.ATENDIMENTO, case
                                when cur.decisao = 'confirmado' then safe_cast(nullif(cur.atend_internacao, '') as INT64)
                                end
                ) as atend_internacao,
       coalesce(ai.ORIGEM_ATEND, pc.ORIGEM_ATEND) as ORIGEM_ATEND,
       coalesce(ai.Destino, case
                            when cur.decisao = 'confirmado' then nullif(cur.destino, '')
                            end
                ) as Destino,
       coalesce(ai.Unidade, case
                            when cur.decisao = 'confirmado' then nullif(cur.unidade, '')
                            end
                ) as Unidade,
       coalesce(ai.Tipo, case
                         when cur.decisao = 'confirmado' then nullif(cur.tipo, '')
                         end
                ) as Tipo,
       case
        when cid_map.capitulo_cid is null then 'Sem CID'
        else trim(initcap(cid_map.capitulo_cid))
       end as grupo_cid,
       case
        when a.DT_HR_TOTEM_RECEP is null then null
        when extract(hour from a.DT_HR_TOTEM_RECEP) between 7 and 11 then 'Manhã'
        when extract(hour from a.DT_HR_TOTEM_RECEP) between 12 and 17 then 'Tarde'
        when extract(hour from a.DT_HR_TOTEM_RECEP) between 18 and 23 then 'Noite'
        else 'Madrugada' end as turno,
       case
        when a.DT_HR_TOTEM_RECEP is null then null
        when extract(hour from a.DT_HR_TOTEM_RECEP) between 7 and 11 then 1
        when extract(hour from a.DT_HR_TOTEM_RECEP) between 12 and 17 then 2
        when extract(hour from a.DT_HR_TOTEM_RECEP) between 18 and 23 then 3
        else 4
       end as ordem_turno,
       case
        when a.IDADE is null then null
        when a.IDADE between 0 and 2 then '0 a 2'
        when a.IDADE between 3 and 5 then '3 a 5'
        when a.IDADE between 6 and 8 then '6 a 8'
        when a.IDADE between 9 and 11 then '9 a 11'
        when a.IDADE between 12 and 14 then '12 a 14'
        when a.IDADE between 15 and 19 then '15 a 19'
        when a.IDADE between 20 and 29 then '20 a 29'
        when a.IDADE between 30 and 39 then '30 a 39'
        when a.IDADE between 40 and 49 then '40 a 49'
        when a.IDADE between 50 and 59 then '50 a 59'
        else '60 ou mais' end as faixa_etaria,
       extract(hour from a.DT_HR_TOTEM_RECEP) as hora_chegada,
       concat(
        lpad(cast(div(extract(hour from a.DT_HR_TOTEM_RECEP), 2) * 2 as string), 2, '0'), '-',
        lpad(cast(div(extract(hour from a.DT_HR_TOTEM_RECEP), 2) * 2 + 2 as string), 2, '0'), 'h'
       ) as faixa_hora_2h,
       case 
        when a.DT_HR_TOTEM_RECEP is null then null
        when extract(dayofweek from a.DT_HR_TOTEM_RECEP) = 1 then 'Dom'
        when extract(dayofweek from a.DT_HR_TOTEM_RECEP) = 2 then 'Seg'
        when extract(dayofweek from a.DT_HR_TOTEM_RECEP) = 3 then 'Ter'
        when extract(dayofweek from a.DT_HR_TOTEM_RECEP) = 4 then 'Qua'
        when extract(dayofweek from a.DT_HR_TOTEM_RECEP) = 5 then 'Qui'
        when extract(dayofweek from a.DT_HR_TOTEM_RECEP) = 6 then 'Sex'
        else 'Sáb' end as dia_semana,
       extract(dayofweek from a.DT_HR_TOTEM_RECEP) as ordem_dia_semana,
       case
        when a.IDADE is null then null
        when a.IDADE between 0 and 2 then 1
        when a.IDADE between 3 and 5 then 2
        when a.IDADE between 6 and 8 then 3
        when a.IDADE between 9 and 11 then 4
        when a.IDADE between 12 and 14 then 5
        when a.IDADE between 15 and 19 then 6
        when a.IDADE between 20 and 29 then 7
        when a.IDADE between 30 and 39 then 8
        when a.IDADE between 40 and 49 then 9
        when a.IDADE between 50 and 59 then 10
        else 11 end as ordem_faixa_etaria, 
       case
        when a.flag_prevalece = 'conversao' then 1
        when a.flag_prevalece = 'evasao' then 0
        when ai.ATENDIMENTO is not null then 1
        when cur.decisao = 'confirmado' then 1
        else 0 end as fl_conversao,
       case when r.CD_ATENDIMENTO is not null then 1 else 0 end as fl_retorno_48h,
       case
        when a.flag_prevalece = 'evasao' then 1
        when a.flag_prevalece = 'conversao' then 0
        when a.MOTIVO_ALTA = 'EVASAO' then 1 else 0 end as fl_evasao,
       case when pc.CD_ATENDIMENTO is not null then 1 else 0 end as fl_suspeito_conversao,
       case
        when a.DT_HR_ALTA is null then 0
        when datetime_diff(a.DT_HR_ALTA, a.DT_HR_TOTEM_RECEP, minute) <= 360 then 1
        else 0 end as fl_alta_na_meta,
       case
        when a.DT_HR_ALTA is null then 'Alta não registrada'
        when datetime_diff(a.DT_HR_ALTA, a.DT_HR_TOTEM_RECEP, minute) < 0 then 'Registro inconsistente'
        when datetime_diff(a.DT_HR_ALTA, a.DT_HR_TOTEM_RECEP, minute) <= 360 then 'Dentro da meta'
        when datetime_diff(a.DT_HR_ALTA, a.DT_HR_TOTEM_RECEP, minute) <= 720 then 'Fora da meta'
        else 'Muito fora da meta'
        end as faixa_sla,
       case
        when a.INI_ATD_MEDICO is null then null
        else datetime_diff(a.INI_ATD_MEDICO, a.DT_HR_TOTEM_RECEP, minute) end as minutos_espera_medica,
       case
        when a.INICIO_CLASSIFICACAO is null then null
        when a.INICIO_CLASSIFICACAO < a.DT_HR_TOTEM_RECEP then null
        else datetime_diff(a.INICIO_CLASSIFICACAO, a.DT_HR_TOTEM_RECEP, minute) end as minutos_espera_classificacao,
       case
        when a.DT_HR_CLASSIF_RISCO is null then null
        when a.DT_HR_CLASSIF_RISCO < a.INICIO_CLASSIFICACAO then null
        else datetime_diff(a.DT_HR_CLASSIF_RISCO, a.INICIO_CLASSIFICACAO, minute) end as minutos_duracao_classificacao,
       case
        when a.DH_CADASTRO_RECEPCAO is null then null
        when a.DH_CADASTRO_RECEPCAO < a.DT_HR_CLASSIF_RISCO then null
        else datetime_diff(a.DH_CADASTRO_RECEPCAO, a.DT_HR_CLASSIF_RISCO, minute) end as minutos_espera_cadastro,
       case
        when a.FIM_CAD_RECEP is null then null
        when a.FIM_CAD_RECEP < a.DH_CADASTRO_RECEPCAO then null
        else datetime_diff(a.FIM_CAD_RECEP, a.DH_CADASTRO_RECEPCAO, minute) end as minutos_duracao_cadastro,
       case
        when a.INI_ATD_MEDICO is null then null
        when a.INI_ATD_MEDICO < a.FIM_CAD_RECEP then null
        else datetime_diff(a.INI_ATD_MEDICO, a.FIM_CAD_RECEP, minute) end as minutos_espera_medica_pos_cadastro,
       case
        when a.FIM_ATD_MEDICO is null then null
        when a.FIM_ATD_MEDICO < a.INI_ATD_MEDICO then null
        else datetime_diff(a.FIM_ATD_MEDICO, a.INI_ATD_MEDICO, minute) end as minutos_duracao_atendimento_medico,
       case
        when a.DT_HR_ALTA is null then null
        else datetime_diff(a.DT_HR_ALTA, a.DT_HR_TOTEM_RECEP, minute) end as minutos_permanencia_total,
       a.competencia
    from atendimentos as a
    left join atendimento_com_internacoes_unico as ai
    on a.CD_ATENDIMENTO = ai.CD_ATENDIMENTO
    left join retorno_48h as r
    on a.CD_ATENDIMENTO = r.CD_ATENDIMENTO
    left join possivel_conversao_unico as pc
    on a.CD_ATENDIMENTO = pc.CD_ATENDIMENTO
    left join conversao_curada_unica as cur
    on a.CD_ATENDIMENTO = cast(cur.CD_ATENDIMENTO as INT64)
    left join {{ ref('seed_cid_capitulo') }} as cid_map
    on split(a.CID, ' - ')[offset(0)] = cid_map.codigo_cid
),

final as(
    select
        *,
        datetime_diff(
            lead(DT_HR_TOTEM_RECEP)
            over(partition by CD_PACIENTE order by DT_HR_TOTEM_RECEP),
            DT_HR_TOTEM_RECEP, minute) as minutos_ate_proxima_visita,
        case
         when lead(DT_HR_TOTEM_RECEP) over(partition by CD_PACIENTE order by DT_HR_TOTEM_RECEP) is null then null
         when lead(CID) over(partition by CD_PACIENTE order by DT_HR_TOTEM_RECEP) = '-' or CID = '-' then 'CID NÃO INFORMADO'
         when lead(CID) over(partition by CD_PACIENTE order by DT_HR_TOTEM_RECEP) = CID then 'MESMO CID'
         else 'OUTRO CID'
        end as comparacao_cid_proxima_visita,
        lead(fl_conversao) over(partition by CD_PACIENTE order by DT_HR_TOTEM_RECEP) as fl_conversao_proxima_visita
    from base
),

faixas as(
    select *,
    case
     when minutos_ate_proxima_visita <= 2880 then 'ATÉ 2 DIAS'
     when minutos_ate_proxima_visita <= 10080 then '3 A 7 DIAS'
     when minutos_ate_proxima_visita <= 43200 then '8 A 30 DIAS'
     when minutos_ate_proxima_visita is null then 'NÃO RETORNOU'
     else '> 30 DIAS'
    end as faixa_retorno,
    case
     when minutos_ate_proxima_visita <= 2880 then 1
     when minutos_ate_proxima_visita <= 10080 then 2
     when minutos_ate_proxima_visita <= 43200 then 3
     when minutos_ate_proxima_visita is null then 5
     else 4
    end as ordem_faixa_retorno,
    case
     when fl_evasao = 1 then 'evadiu'
     else 'não evadiu'
    end as status_evasao
    from final
)

select * from faixas