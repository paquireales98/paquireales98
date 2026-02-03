function cfg = cultivo(cfg, nombre, mes)
% nombre del cultivo y mes de siembra (1 al 12)

if strcmp(nombre, "lechuga")
    % Cuadro 12, FAO-56, pág 110
    cfg.cultivo.Kcb_ini = 0.15;
    cfg.cultivo.Kcb_med = 0.9;
    cfg.cultivo.Kcb_fin = 0.9;
    
    % Altura máxima del cultivo
    cfg.cultivo.h_max = 0.3;  % [m]
    cfg.cultivo.h_min = 0.05; % [m]
    
    % Etapas del cultivo (Cuadro 17, FAO-56, pág 137)
    if mes == 4
        cfg.cultivo.etapa.L_ini = 20;
        cfg.cultivo.etapa.L_des = 30;
        cfg.cultivo.etapa.L_med = 15;
        cfg.cultivo.etapa.L_fin = 10;
    elseif mes == 11 || mes == 12 || mes == 1
        cfg.cultivo.etapa.L_ini = 30;
        cfg.cultivo.etapa.L_des = 40;
        cfg.cultivo.etapa.L_med = 25;
        cfg.cultivo.etapa.L_fin = 10;
    elseif mes == 2
        cfg.cultivo.etapa.L_ini = 35;
        cfg.cultivo.etapa.L_des = 50;
        cfg.cultivo.etapa.L_med = 45;
        cfg.cultivo.etapa.L_fin = 10;
    end
    
    % Profundidad de raíces (Cuadro 22, pág 163)
    cfg.cultivo.Zr_min = 0.15;  % [m]
    cfg.cultivo.Zr_max = 0.4;   % [m] (0.3-0.5 en tabla)
    
    % ========== PARÁMETROS FAO-56 ==========
    
    % Capa evaporante (pág 144)
    cfg.fao.Ze_m = 0.10;  % [m] espesor capa evaporante
    
    % Fracción de agotamiento permitido (Tabla 22, pág 163)
    cfg.fao.p_base = 0.30;  % Lechuga ≈ 0.3
    % Nota: Para arcillas reducir 5-10%, para arenas aumentar 5-10%
    
    % ========== CONFIGURACIÓN DE RIEGO ==========
    
    % Tipo de sistema (para calcular fw)
    cfg.cultivo.tipo_riego = 'goteo';  % 'goteo', 'aspersion', 'gravedad'
    
    % Fracción mojada BASE (Tabla 20, pág 148, o Ec. 76)
    switch cfg.cultivo.tipo_riego
        case 'aspersion'
            cfg.fao.fw_irrig = 1.0;     % Toda la superficie
        case 'goteo'
            % Opción A: Valor empírico de tabla
            cfg.fao.fw_irrig = 0.3;     % Típico para goteo 0.3-0.4
            
            % Opción B: Calcular con Ec. 76 (si tienes datos)
            % n_emis = 2;  % emisores por planta
            % W_wet = 0.4;  % diámetro mojado [m]
            % S_p = 0.3;    % espaciamiento en hilera [m]
            % S_l = 0.4;    % espaciamiento entre hileras [m]
            % cfg.fao.fw_irrig = (n_emis * W_wet) / (S_p * S_l);
        case 'gravedad'
            cfg.fao.fw_irrig = 1.0;
    end
    
    % ========== SOMBREADO DEL CULTIVO ==========
    % ¡AQUÍ ESTÁ TU BOOLEANO!
    % Activar si el sistema de riego está DEBAJO del follaje
    % (usa Ecuación 70, pág 146, para ajustar fw según fc)
    cfg.cultivo.riego_bajo_follaje = true;  % true/false
    
    % Nota: Si true, fw se calculará como:
    %   fw = min(1, fc + (1-fc)/2)  cuando fc > 0
    % Si false, se usa cfg.fao.fw_irrig directamente
    
    % ========== OTROS PARÁMETROS ==========
    
    % Lluvia significativa (para ajustar fw en días de lluvia)
    cfg.fao.rain_sig_mm = 2.0;  % [mm] - si P > 2mm, considerar fw=1
    
elseif strcmp(nombre, "fresa")
    % Cuadro 12, FAO-56, pág 110
    cfg.cultivo.Kcb_ini = 0.15;
    cfg.cultivo.Kcb_med = 0.9;
    cfg.cultivo.Kcb_fin = 0.9;
    
    % Altura máxima del cultivo
    cfg.cultivo.h_max = 0.3;  % [m]
    cfg.cultivo.h_min = 0.05; % [m]
    
    % Etapas del cultivo (Cuadro 17, FAO-56, pág 137)
    if mes == 4
        cfg.cultivo.etapa.L_ini = 20;
        cfg.cultivo.etapa.L_des = 30;
        cfg.cultivo.etapa.L_med = 15;
        cfg.cultivo.etapa.L_fin = 10;
    elseif mes == 11 || mes == 12 || mes == 1
        cfg.cultivo.etapa.L_ini = 30;
        cfg.cultivo.etapa.L_des = 40;
        cfg.cultivo.etapa.L_med = 25;
        cfg.cultivo.etapa.L_fin = 10;
    elseif mes == 2
        cfg.cultivo.etapa.L_ini = 35;
        cfg.cultivo.etapa.L_des = 50;
        cfg.cultivo.etapa.L_med = 45;
        cfg.cultivo.etapa.L_fin = 10;
    end
    
    % ========== PARÁMETROS FAO-56 ==========
    
    % Capa evaporante (pág 144)
    cfg.fao.Ze_m = 0.10;  % [m] espesor capa evaporante
    
    % Fracción de agotamiento permitido (Tabla 22, pág 163)
    cfg.fao.p_base = 0.30;  % Lechuga ≈ 0.3
    % Nota: Para arcillas reducir 5-10%, para arenas aumentar 5-10%
    
    % ========== CONFIGURACIÓN DE RIEGO ==========
    
    % Tipo de sistema (para calcular fw)
    cfg.cultivo.tipo_riego = 'goteo';  % 'goteo', 'aspersion', 'gravedad'
    
    % Fracción mojada BASE (Tabla 20, pág 148, o Ec. 76)
    switch cfg.cultivo.tipo_riego
        case 'aspersion'
            cfg.fao.fw_irrig = 1.0;     % Toda la superficie
        case 'goteo'
            % Opción A: Valor empírico de tabla
            cfg.fao.fw_irrig = 0.3;     % Típico para goteo 0.3-0.4
            
            % Opción B: Calcular con Ec. 76 (si tienes datos)
            % n_emis = 2;  % emisores por planta
            % W_wet = 0.4;  % diámetro mojado [m]
            % S_p = 0.3;    % espaciamiento en hilera [m]
            % S_l = 0.4;    % espaciamiento entre hileras [m]
            % cfg.fao.fw_irrig = (n_emis * W_wet) / (S_p * S_l);
        case 'gravedad'
            cfg.fao.fw_irrig = 1.0;
    end
    
    % ========== SOMBREADO DEL CULTIVO ==========
    % ¡AQUÍ ESTÁ TU BOOLEANO!
    % Activar si el sistema de riego está DEBAJO del follaje
    % (usa Ecuación 70, pág 146, para ajustar fw según fc)
    cfg.cultivo.riego_bajo_follaje = true;  % true/false
    
    % Nota: Si true, fw se calculará como:
    %   fw = min(1, fc + (1-fc)/2)  cuando fc > 0
    % Si false, se usa cfg.fao.fw_irrig directamente
    
    % ========== OTROS PARÁMETROS ==========
    
    % Lluvia significativa (para ajustar fw en días de lluvia)
    cfg.fao.rain_sig_mm = 2.0;  % [mm] - si P > 2mm, considerar fw=1
end

end