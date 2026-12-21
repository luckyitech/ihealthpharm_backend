package com.ihealthpharm.stock.dao;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

import com.ihealthpharm.stock.model.StockLocationLogModel;

@Repository
public interface StockLocationLogRepository extends JpaRepository<StockLocationLogModel, Integer> {

}
